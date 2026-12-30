import Foundation

/// A lesson pack: one unit on the learning path, loaded from a JSON file.
/// See LESSON_FORMAT.md at the repository root for the full schema.
nonisolated struct LessonPack: Codable, Identifiable, Hashable, Sendable {
    static let currentSchemaVersion = 1

    var schemaVersion: Int
    var id: String
    var order: Int
    var title: Bilingual
    var summary: String?
    /// SF Symbol name shown on the path card.
    var icon: String?
    var accent: PackAccent?
    /// Pack ids that must be completed before this one unlocks.
    var requires: [String]?
    /// Short word → English gloss pairs used by word lookups and the sentence builder.
    var glossary: [String: String]?
    var activities: [Activity]

    func activity(_ id: String) -> Activity? { activities.first { $0.id == id } }

    /// Looks up a gloss case-insensitively.
    func gloss(for word: String) -> String? {
        guard let glossary else { return nil }
        if let hit = glossary[word] { return hit }
        let key = Syllables.normalize(word)
        return glossary.first { Syllables.normalize($0.key) == key }?.value
    }
}

nonisolated enum PackAccent: String, Codable, Sendable {
    case green, clay, gold
}

/// Text in Vietnamese with an English counterpart. Decodes from `{"vi": …, "en": …}`
/// or from a plain string (used for both).
nonisolated struct Bilingual: Codable, Hashable, Sendable {
    var vi: String
    var en: String

    init(vi: String, en: String) { self.vi = vi; self.en = en }

    init(from decoder: Decoder) throws {
        if let single = try? decoder.singleValueContainer().decode(String.self) {
            vi = single; en = single; return
        }
        let c = try decoder.container(keyedBy: CodingKeys.self)
        vi = try c.decode(String.self, forKey: .vi)
        en = try c.decodeIfPresent(String.self, forKey: .en) ?? vi
    }

    var combined: String { vi == en ? vi : "\(vi) · \(en)" }
}

// MARK: - Activities

nonisolated enum ActivityKind: String, Codable, CaseIterable, Sendable {
    case toneExplorer, quiz, phrasebook, vocab, conversation, spotError, buildSentence

    var label: Bilingual {
        switch self {
        case .toneExplorer: Bilingual(vi: "Thanh điệu", en: "Tone explorer")
        case .quiz: Bilingual(vi: "Bài tập", en: "Quiz")
        case .phrasebook: Bilingual(vi: "Mẫu câu", en: "Phrasebook")
        case .vocab: Bilingual(vi: "Từ vựng", en: "Vocabulary")
        case .conversation: Bilingual(vi: "Hội thoại", en: "Conversation")
        case .spotError: Bilingual(vi: "Tìm lỗi", en: "Spot the wrong tone")
        case .buildSentence: Bilingual(vi: "Xếp câu", en: "Build the sentence")
        }
    }

    var symbol: String {
        switch self {
        case .toneExplorer: "waveform.path"
        case .quiz: "checklist"
        case .phrasebook: "book.closed"
        case .vocab: "rectangle.on.rectangle"
        case .conversation: "bubble.left.and.bubble.right"
        case .spotError: "magnifyingglass"
        case .buildSentence: "square.grid.2x2"
        }
    }
}

/// One activity inside a pack. Encoded with a `type` discriminator.
nonisolated enum Activity: Codable, Hashable, Identifiable, Sendable {
    case toneExplorer(ToneExplorerActivity)
    case quiz(QuizActivity)
    case phrasebook(PhrasebookActivity)
    case vocab(VocabActivity)
    case conversation(ConversationActivity)
    case spotError(SpotErrorActivity)
    case buildSentence(BuildSentenceActivity)

    private enum CodingKeys: String, CodingKey { case type }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let type = try c.decode(String.self, forKey: .type)
        guard let kind = ActivityKind(rawValue: type) else {
            throw DecodingError.dataCorruptedError(forKey: .type, in: c,
                debugDescription: "Unknown activity type “\(type)”. Expected one of: \(ActivityKind.allCases.map(\.rawValue).joined(separator: ", ")).")
        }
        switch kind {
        case .toneExplorer: self = .toneExplorer(try ToneExplorerActivity(from: decoder))
        case .quiz: self = .quiz(try QuizActivity(from: decoder))
        case .phrasebook: self = .phrasebook(try PhrasebookActivity(from: decoder))
        case .vocab: self = .vocab(try VocabActivity(from: decoder))
        case .conversation: self = .conversation(try ConversationActivity(from: decoder))
        case .spotError: self = .spotError(try SpotErrorActivity(from: decoder))
        case .buildSentence: self = .buildSentence(try BuildSentenceActivity(from: decoder))
        }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(kind.rawValue, forKey: .type)
        switch self {
        case .toneExplorer(let a): try a.encode(to: encoder)
        case .quiz(let a): try a.encode(to: encoder)
        case .phrasebook(let a): try a.encode(to: encoder)
        case .vocab(let a): try a.encode(to: encoder)
        case .conversation(let a): try a.encode(to: encoder)
        case .spotError(let a): try a.encode(to: encoder)
        case .buildSentence(let a): try a.encode(to: encoder)
        }
    }

    var kind: ActivityKind {
        switch self {
        case .toneExplorer: .toneExplorer
        case .quiz: .quiz
        case .phrasebook: .phrasebook
        case .vocab: .vocab
        case .conversation: .conversation
        case .spotError: .spotError
        case .buildSentence: .buildSentence
        }
    }

    var id: String {
        switch self {
        case .toneExplorer(let a): a.id
        case .quiz(let a): a.id
        case .phrasebook(let a): a.id
        case .vocab(let a): a.id
        case .conversation(let a): a.id
        case .spotError(let a): a.id
        case .buildSentence(let a): a.id
        }
    }

    var title: Bilingual {
        let custom: Bilingual? = switch self {
        case .toneExplorer(let a): a.title
        case .quiz(let a): a.title
        case .phrasebook(let a): a.title
        case .vocab(let a): a.title
        case .conversation(let a): a.title
        case .spotError(let a): a.title
        case .buildSentence(let a): a.title
        }
        return custom ?? kind.label
    }

    /// Number of scorable items, used for progress labels.
    var itemCount: Int {
        switch self {
        case .toneExplorer(let a): a.words.count
        case .quiz(let a): a.questions.count
        case .phrasebook(let a): a.phrases.count
        case .vocab(let a): a.cards.count
        case .conversation(let a): a.turns.count
        case .spotError(let a): a.items.count
        case .buildSentence(let a): a.items.count
        }
    }
}

// MARK: Tone explorer

nonisolated struct ToneExplorerActivity: Codable, Hashable, Sendable {
    var id: String
    var title: Bilingual?
    /// The base syllable shown in the header, e.g. "ma".
    var syllable: String
    var words: [ToneWord]
    var tip: String?
    /// Correct answers in listening practice needed to complete the activity.
    var practiceGoal: Int?

    struct ToneWord: Codable, Hashable, Sendable, Identifiable {
        var word: String
        var meaning: String
        var id: String { word }
        var tone: Tone { Tone.of(word) }
    }
}

// MARK: Quiz

nonisolated struct QuizActivity: Codable, Hashable, Sendable {
    var id: String
    var title: Bilingual?
    var questions: [Question]

    struct Question: Codable, Hashable, Sendable {
        /// Instruction line, e.g. {"vi": "Chọn nghĩa đúng", "en": "Pick the meaning"}.
        var ask: Bilingual
        var prompt: String
        /// Text spoken by the play button and after checking. Omit for no audio.
        var audio: String?
        var options: [String]
        /// Zero-based index into `options`.
        var answer: Int
        var note: String?
    }
}

// MARK: Phrasebook

nonisolated struct PhrasebookActivity: Codable, Hashable, Sendable {
    var id: String
    var title: Bilingual?
    var phrases: [Phrase]

    struct Phrase: Codable, Hashable, Sendable, Identifiable {
        /// Northern (Hà Nội) form; also used when `south` is absent.
        var vi: String
        var south: String?
        var en: String
        var words: [WordGloss]
        var southWords: [WordGloss]?
        var id: String { vi }

        func text(for dialect: Dialect) -> String { dialect == .south ? (south ?? vi) : vi }
        func glosses(for dialect: Dialect) -> [WordGloss] { dialect == .south ? (southWords ?? words) : words }
        var differs: Bool { south != nil && south != vi }
    }
}

nonisolated struct WordGloss: Codable, Hashable, Sendable {
    var vi: String
    var en: String
}

// MARK: Vocabulary

nonisolated struct VocabActivity: Codable, Hashable, Sendable {
    var id: String
    var title: Bilingual?
    var cards: [Card]

    struct Card: Codable, Hashable, Sendable, Identifiable {
        var vi: String
        var en: String
        var example: String?
        var exampleEn: String?
        var id: String { vi }
        var syllables: [String] { Syllables.split(vi) }
        var tones: [Tone] { syllables.map(Tone.of) }
    }
}

// MARK: Conversation

nonisolated struct ConversationActivity: Codable, Hashable, Sendable {
    var id: String
    var title: Bilingual?
    var partner: Partner
    var dialect: Dialect?
    var turns: [Turn]
    /// Optional open-ended version of this scene, played with the configured LLM.
    var roleplay: Roleplay?

    struct Partner: Codable, Hashable, Sendable {
        var name: String
        var place: String?
        /// One-letter avatar; defaults to the last word of `name`.
        var initial: String?
        var avatarInitial: String {
            initial ?? String(name.split(separator: " ").last?.first ?? "?")
        }
    }

    struct Turn: Codable, Hashable, Sendable {
        var partner: Bilingual
        var user: Bilingual
        var hint: String?
    }

    struct Roleplay: Codable, Hashable, Sendable {
        /// What the partner is like, written for the LLM.
        var persona: String
        var setting: String
        var goals: [String]
        var opening: String?
    }
}

// MARK: Spot the error

nonisolated struct SpotErrorActivity: Codable, Hashable, Sendable {
    var id: String
    var title: Bilingual?
    var items: [Item]

    struct Item: Codable, Hashable, Sendable {
        /// Sentence words, one of which carries the wrong tone.
        var words: [String]
        var punct: String?
        /// Index of the wrong word in `words`.
        var index: Int
        /// The word with the right tone.
        var correct: String
        var wrongMeaning: String
        /// What the sentence literally says with the mistake.
        var literal: String
        /// What the learner meant to say, in English.
        var en: String

        var wrong: String { words[index] }
        var tone: Tone { Tone.of(correct) }
        var fixed: String {
            var w = words
            w[index] = correct
            return w.joined(separator: " ") + (punct ?? "")
        }
    }
}

// MARK: Build the sentence

nonisolated struct BuildSentenceActivity: Codable, Hashable, Sendable {
    var id: String
    var title: Bilingual?
    var items: [Item]

    struct Item: Codable, Hashable, Sendable {
        var en: String
        var vi: String
        /// Words in the correct order.
        var answer: [String]
        /// Look-alike tiles, usually tone twins of answer words.
        var distractors: [String]
    }
}
