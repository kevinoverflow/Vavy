import Foundation

/// Derived view of the curriculum: what's unlocked, what's next, what's due.
struct LearningPath {
    let content: ContentStore
    let progress: ProgressStore

    enum Status: Equatable {
        case complete
        case inProgress(done: Int, total: Int)
        case new
        case locked(after: String)

        var isLocked: Bool { if case .locked = self { true } else { false } }
    }

    func isUnlocked(_ pack: LessonPack) -> Bool {
        #if DEBUG
        // Launch with -VavyUnlockAll to reach every unit while developing.
        if ProcessInfo.processInfo.arguments.contains("-VavyUnlockAll") { return true }
        #endif
        return (pack.requires ?? []).allSatisfy { id in
            guard let required = content.pack(id) else { return true } // missing prerequisite never blocks
            return progress.isComplete(required)
        }
    }

    func status(_ pack: LessonPack) -> Status {
        guard isUnlocked(pack) else {
            let blocker = (pack.requires ?? []).compactMap(content.pack).first { !progress.isComplete($0) }
            return .locked(after: blocker.map { "\($0.order)" } ?? "")
        }
        let done = progress.completedActivityIDs(in: pack.id).intersection(pack.activities.map(\.id)).count
        if done == pack.activities.count { return .complete }
        return done == 0 ? .new : .inProgress(done: done, total: pack.activities.count)
    }

    var unlockedPacks: [LessonPack] { content.packs.filter(isUnlocked) }

    /// The first unfinished activity in the first unfinished unlocked pack.
    func nextActivity() -> (LessonPack, Activity)? {
        for pack in unlockedPacks {
            let done = progress.completedActivityIDs(in: pack.id)
            if let next = pack.activities.first(where: { !done.contains($0.id) }) { return (pack, next) }
        }
        return nil
    }

    // MARK: Vocabulary

    struct DeckCard: Identifiable, Hashable {
        var packID: String
        var card: VocabActivity.Card
        var key: String { ProgressStore.cardKey(pack: packID, card: card) }
        var id: String { key }
    }

    func allCards() -> [DeckCard] {
        unlockedPacks.flatMap { pack in
            pack.activities.flatMap { activity -> [DeckCard] in
                guard case .vocab(let v) = activity else { return [] }
                return v.cards.map { DeckCard(packID: pack.id, card: $0) }
            }
        }
    }

    func dueCards(limit: Int = 20) -> [DeckCard] {
        Array(allCards().filter { progress.isDue($0.key) }.prefix(limit))
    }

    func wordOfTheDay(on date: Date = .now) -> DeckCard? {
        let cards = allCards()
        guard !cards.isEmpty else { return nil }
        let day = Calendar.current.ordinality(of: .day, in: .era, for: date) ?? 0
        return cards[day % cards.count]
    }

    // MARK: Collections across packs

    func conversations() -> [(LessonPack, ConversationActivity)] {
        unlockedPacks.flatMap { pack in
            pack.activities.compactMap { if case .conversation(let c) = $0 { (pack, c) } else { nil } }
        }
    }

    func phrasebooks() -> [(LessonPack, PhrasebookActivity)] {
        content.packs.flatMap { pack in
            pack.activities.compactMap { if case .phrasebook(let p) = $0 { (pack, p) } else { nil } }
        }
    }

    func toneExplorer() -> (LessonPack, ToneExplorerActivity)? {
        for pack in content.packs {
            for activity in pack.activities { if case .toneExplorer(let t) = activity { return (pack, t) } }
        }
        return nil
    }

    /// Mixed practice from every unlocked pack, newest units first.
    func mixedSpotError(limit: Int = 5) -> (LessonPack, Activity)? {
        let items: [SpotErrorActivity.Item] = unlockedPacks.reversed().flatMap { pack in
            pack.activities.flatMap { activity -> [SpotErrorActivity.Item] in
                if case .spotError(let s) = activity { return s.items }
                return []
            }
        }
        guard !items.isEmpty, let host = unlockedPacks.last else { return nil }
        let picked = Array(items.shuffled().prefix(limit))
        return (host, .spotError(SpotErrorActivity(id: "mix-spot", title: Bilingual(vi: "Tìm lỗi", en: "Spot the error"), items: picked)))
    }

    func mixedBuild(limit: Int = 4) -> (LessonPack, Activity)? {
        var glossary: [String: String] = [:]
        let items = unlockedPacks.reversed().flatMap { pack -> [BuildSentenceActivity.Item] in
            glossary.merge(pack.glossary ?? [:]) { a, _ in a }
            return pack.activities.flatMap { activity -> [BuildSentenceActivity.Item] in
                if case .buildSentence(let b) = activity { return b.items }
                return []
            }
        }
        guard !items.isEmpty, var host = unlockedPacks.last else { return nil }
        host.glossary = glossary
        let picked = Array(items.shuffled().prefix(limit))
        return (host, .buildSentence(BuildSentenceActivity(id: "mix-build", title: Bilingual(vi: "Xếp câu", en: "Build it"), items: picked)))
    }

    /// Looks a word up across every pack's glossary, phrasebook glosses and vocabulary.
    func gloss(for word: String) -> String? {
        let key = Syllables.normalize(word)
        for pack in content.packs {
            if let hit = pack.gloss(for: word) { return hit }
            for activity in pack.activities {
                switch activity {
                case .vocab(let v): if let c = v.cards.first(where: { Syllables.normalize($0.vi) == key }) { return c.en }
                case .phrasebook(let p):
                    for phrase in p.phrases {
                        if let g = (phrase.words + (phrase.southWords ?? [])).first(where: { Syllables.normalize($0.vi) == key }) { return g.en }
                    }
                default: break
                }
            }
        }
        return nil
    }
}
