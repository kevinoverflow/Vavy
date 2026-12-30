import Foundation
import SwiftData

/// A finished run of one activity.
@Model
final class ActivityRecord {
    var key: String
    var packID: String
    var activityID: String
    var score: Int
    var total: Int
    var completedAt: Date

    init(packID: String, activityID: String, score: Int, total: Int, completedAt: Date = .now) {
        self.key = "\(packID)/\(activityID)"
        self.packID = packID
        self.activityID = activityID
        self.score = score
        self.total = total
        self.completedAt = completedAt
    }
}

/// Spaced-repetition state for one vocabulary card.
@Model
final class CardState {
    @Attribute(.unique) var key: String
    var due: Date
    /// Current interval in days.
    var interval: Double
    var ease: Double
    var reps: Int
    var lapses: Int
    var lastReviewed: Date?

    init(key: String) {
        self.key = key
        self.due = .now
        self.interval = 0
        self.ease = 2.5
        self.reps = 0
        self.lapses = 0
    }
}

/// XP earned at one moment; summed per day for the daily goal and streak.
@Model
final class XPEvent {
    var date: Date
    var amount: Int
    var reason: String

    init(amount: Int, reason: String, date: Date = .now) {
        self.amount = amount
        self.reason = reason
        self.date = date
    }
}

/// Only reliable, tone-comparable attempts enter the weekly denominator.
@Model
final class ToneAttempt {
    var date: Date
    var dialect: String
    var tone: String
    var matched: Bool

    init(tone: Tone, dialect: Dialect, matched: Bool, date: Date = .now) {
        self.tone = tone.rawValue
        self.dialect = dialect.rawValue
        self.matched = matched
        self.date = date
    }
}

/// A syllable spoken with the wrong tone, kept for "tones to drill".
@Model
final class ToneSlip {
    var word: String
    var expectedTone: String
    var heardTone: String
    var date: Date

    init(word: String, expected: Tone, heard: Tone, date: Date = .now) {
        self.word = word
        self.expectedTone = expected.rawValue
        self.heardTone = heard.rawValue
        self.date = date
    }
}

/// An AI role-play kept so the learner can reread or continue it.
@Model
final class SavedConversation {
    @Attribute(.unique) var id: UUID
    var startedAt: Date
    var updatedAt: Date
    var partnerName: String
    var setting: String
    var lastLine: String
    var finished: Bool
    /// JSON of the scene, the visible transcript and the LLM history, so a resumed chat has the same context.
    var sceneData: Data
    var linesData: Data
    var historyData: Data

    init(id: UUID = UUID(), scene: ConversationActivity) {
        self.id = id
        self.startedAt = .now
        self.updatedAt = .now
        self.partnerName = scene.partner.name
        self.setting = scene.roleplay?.setting ?? ""
        self.lastLine = ""
        self.finished = false
        self.sceneData = (try? JSONEncoder().encode(scene)) ?? Data()
        self.linesData = Data()
        self.historyData = Data()
    }

    var scene: ConversationActivity? { try? JSONDecoder().decode(ConversationActivity.self, from: sceneData) }
    var lines: [RoleplayLine] { (try? JSONDecoder().decode([RoleplayLine].self, from: linesData)) ?? [] }
    var history: [LLMMessage] { (try? JSONDecoder().decode([LLMMessage].self, from: historyData)) ?? [] }
}

/// One bubble in an AI role-play transcript.
nonisolated struct RoleplayLine: Identifiable, Codable, Hashable, Sendable {
    var id = UUID()
    var fromUser: Bool
    var vi: String
    var en: String = ""
    var fix: String?
}
