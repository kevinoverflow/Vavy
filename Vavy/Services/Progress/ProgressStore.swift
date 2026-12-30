import Foundation
import Observation
import SwiftData

/// Reads and writes learner progress. Views observe `revision` to refresh after writes.
@Observable
final class ProgressStore {
    let context: ModelContext
    /// Bumped on every write so views that read through this store re-render.
    private(set) var revision = 0

    init(context: ModelContext) {
        self.context = context
    }

    private func save() {
        try? context.save()
        revision += 1
    }

    // MARK: XP and streak

    func addXP(_ amount: Int, reason: String) {
        guard amount > 0 else { return }
        context.insert(XPEvent(amount: amount, reason: reason))
        save()
    }

    func xp(on day: Date = .now) -> Int {
        _ = revision
        let start = Calendar.current.startOfDay(for: day)
        let end = Calendar.current.date(byAdding: .day, value: 1, to: start)!
        let events = (try? context.fetch(FetchDescriptor<XPEvent>(predicate: #Predicate { $0.date >= start && $0.date < end }))) ?? []
        return events.reduce(0) { $0 + $1.amount }
    }

    var totalXP: Int {
        _ = revision
        return ((try? context.fetch(FetchDescriptor<XPEvent>())) ?? []).reduce(0) { $0 + $1.amount }
    }

    /// Consecutive days with XP, counting today if it has XP, else ending yesterday.
    var streak: Int {
        _ = revision
        let events = (try? context.fetch(FetchDescriptor<XPEvent>())) ?? []
        let cal = Calendar.current
        let days = Set(events.map { cal.startOfDay(for: $0.date) })
        var day = cal.startOfDay(for: .now)
        if !days.contains(day) { day = cal.date(byAdding: .day, value: -1, to: day)! }
        var count = 0
        while days.contains(day) {
            count += 1
            day = cal.date(byAdding: .day, value: -1, to: day)!
        }
        return count
    }

    // MARK: Activities

    func recordCompletion(pack: String, activity: String, score: Int, total: Int, xp: Int) {
        context.insert(ActivityRecord(packID: pack, activityID: activity, score: score, total: total))
        if xp > 0 { context.insert(XPEvent(amount: xp, reason: "\(pack)/\(activity)")) }
        save()
    }

    func completedActivityIDs(in packID: String) -> Set<String> {
        _ = revision
        let records = (try? context.fetch(FetchDescriptor<ActivityRecord>(predicate: #Predicate { $0.packID == packID }))) ?? []
        return Set(records.map(\.activityID))
    }

    func isComplete(_ pack: LessonPack) -> Bool {
        let done = completedActivityIDs(in: pack.id)
        return pack.activities.allSatisfy { done.contains($0.id) }
    }

    func bestScore(pack: String, activity: String) -> (score: Int, total: Int)? {
        _ = revision
        let key = "\(pack)/\(activity)"
        let records = (try? context.fetch(FetchDescriptor<ActivityRecord>(predicate: #Predicate { $0.key == key }))) ?? []
        return records.max { Double($0.score) / Double(max($0.total, 1)) < Double($1.score) / Double(max($1.total, 1)) }
            .map { ($0.score, $0.total) }
    }

    // MARK: Spaced repetition

    enum Rating: Int, CaseIterable, Identifiable {
        case again, hard, good, easy
        var id: Int { rawValue }
        var label: String { ["Lại", "Khó", "Tốt", "Dễ"][rawValue] }
        var english: String { ["Again", "Hard", "Good", "Easy"][rawValue] }
    }

    static func cardKey(pack: String, card: VocabActivity.Card) -> String { "\(pack)/\(card.vi)" }

    func state(for key: String) -> CardState? {
        _ = revision
        return try? context.fetch(FetchDescriptor<CardState>(predicate: #Predicate { $0.key == key })).first
    }

    func isDue(_ key: String, at now: Date = .now) -> Bool {
        guard let s = state(for: key) else { return true }
        return s.due <= now
    }

    func isLearned(_ key: String) -> Bool { (state(for: key)?.reps ?? 0) > 0 }

    /// Next interval in minutes for a rating, without saving.
    func preview(_ rating: Rating, key: String) -> Double {
        Self.schedule(rating, interval: state(for: key)?.interval ?? 0, ease: state(for: key)?.ease ?? 2.5).minutes
    }

    /// Schedules the next review. `counted: false` (a card the learner could not say yet) neither
    /// marks the card as learned nor awards XP.
    func rate(_ rating: Rating, key: String, counted: Bool = true) {
        let s = state(for: key) ?? { let c = CardState(key: key); context.insert(c); return c }()
        let next = Self.schedule(rating, interval: s.interval, ease: s.ease)
        s.interval = next.minutes / 1440
        s.ease = next.ease
        s.due = Date.now.addingTimeInterval(next.minutes * 60)
        if counted { s.reps += 1 }
        if rating == .again { s.lapses += 1 }
        s.lastReviewed = .now
        if counted { context.insert(XPEvent(amount: 1, reason: "card")) }
        save()
    }

    /// SM-2 style scheduling. New cards: 1 min, 10 min, 1 day, 4 days.
    static func schedule(_ rating: Rating, interval days: Double, ease: Double) -> (minutes: Double, ease: Double) {
        if days < 1 {
            switch rating {
            case .again: return (1, max(1.3, ease - 0.2))
            case .hard: return (10, max(1.3, ease - 0.15))
            case .good: return (1440, ease)
            case .easy: return (4 * 1440, ease + 0.15)
            }
        }
        switch rating {
        case .again: return (10, max(1.3, ease - 0.2))
        case .hard: return (days * 1.2 * 1440, max(1.3, ease - 0.15))
        case .good: return (days * ease * 1440, ease)
        case .easy: return (days * ease * 1.3 * 1440, ease + 0.15)
        }
    }

    static func intervalLabel(minutes: Double) -> String {
        if minutes < 60 { return "\(Int(minutes.rounded())) phút" }
        if minutes < 1440 { return "\(Int((minutes / 60).rounded())) giờ" }
        let days = minutes / 1440
        if days < 31 { return "\(Int(days.rounded())) ngày" }
        return "\(Int((days / 30).rounded())) tháng"
    }

    // MARK: Tone slips

    func recordSpeech(_ result: PronunciationResult) {
        guard result.uncertainty == nil else { return }
        for v in result.verdicts {
            switch v.status {
            case .wrongTone(_, let heard):
                context.insert(ToneSlip(word: v.expected, expected: v.expectedTone, heard: heard))
            case .correct: break
            default: continue
            }
            context.insert(ToneAttempt(tone: v.expectedTone, dialect: result.dialect, matched: v.isCorrect))
        }
        save()
    }

    struct ToneCount {
        var matches = 0
        var total = 0
        var misses: Int { total - matches }
    }

    func weeklyTones(_ dialect: Dialect, now: Date = .now) -> [Tone: ToneCount] {
        _ = revision
        let since = now.addingTimeInterval(-7 * 86400)
        let key = dialect.rawValue
        let query = FetchDescriptor<ToneAttempt>(predicate: #Predicate {
            $0.dialect == key && $0.date >= since && $0.date <= now
        })
        var counts: [Tone: ToneCount] = [:]
        for attempt in (try? context.fetch(query)) ?? [] {
            guard let tone = Tone(rawValue: attempt.tone) else { continue }
            counts[tone, default: ToneCount()].total += 1
            if attempt.matched { counts[tone]?.matches += 1 }
        }
        return counts
    }

    func recentSlips(limit: Int = 6) -> [ToneSlip] {
        _ = revision
        var d = FetchDescriptor<ToneSlip>(sortBy: [SortDescriptor(\.date, order: .reverse)])
        d.fetchLimit = limit
        return (try? context.fetch(d)) ?? []
    }

    // MARK: Saved conversations

    func savedConversations() -> [SavedConversation] {
        _ = revision
        return (try? context.fetch(FetchDescriptor<SavedConversation>(sortBy: [SortDescriptor(\.updatedAt, order: .reverse)]))) ?? []
    }

    func savedConversation(_ id: UUID) -> SavedConversation? {
        _ = revision
        return try? context.fetch(FetchDescriptor<SavedConversation>(predicate: #Predicate { $0.id == id })).first
    }

    /// Creates or updates the saved copy of an AI role-play.
    func saveConversation(id: UUID, scene: ConversationActivity, lines: [RoleplayLine], history: [LLMMessage], finished: Bool) {
        let saved = savedConversation(id) ?? { let s = SavedConversation(id: id, scene: scene); context.insert(s); return s }()
        saved.linesData = (try? JSONEncoder().encode(lines)) ?? saved.linesData
        saved.historyData = (try? JSONEncoder().encode(history)) ?? saved.historyData
        saved.lastLine = lines.last?.vi ?? ""
        saved.finished = finished
        saved.updatedAt = .now
        save()
    }

    func deleteConversation(_ conversation: SavedConversation) {
        context.delete(conversation)
        save()
    }

    // MARK: Reset

    func resetAll() {
        try? context.delete(model: ActivityRecord.self)
        try? context.delete(model: CardState.self)
        try? context.delete(model: XPEvent.self)
        try? context.delete(model: ToneSlip.self)
        try? context.delete(model: ToneAttempt.self)
        save()
    }
}
