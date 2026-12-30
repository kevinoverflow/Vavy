import Foundation

/// Prompts used by the AI features. Kept in one place so they are easy to tune.
enum TutorPrompts {
    static let tutorPersona = """
    You are a patient Vietnamese tutor for English-speaking beginners. Always write Vietnamese with full, \
    correct tone marks. Keep answers short and concrete. Explain tones by name (ngang, huyền, sắc, hỏi, ngã, nặng).
    """

    static func explainWord(_ word: String, context: String?, gloss: String?, dialect: Dialect) -> [LLMMessage] {
        var ask = "Explain the Vietnamese word or phrase “\(word)”."
        if let gloss { ask += " The lesson glosses it as “\(gloss)”." }
        if let context { ask += " It appears in: “\(context)”." }
        ask += """
         Reply in English with these short parts:
        1. Meaning(s), most common first.
        2. Tone of each syllable and how to say it.
        3. Two short example sentences in Vietnamese with English translations.
        4. Any \(dialect == .south ? "Northern" : "Southern") dialect difference, if there is one.
        No more than 120 words.
        """
        return [.system(tutorPersona), .user(ask)]
    }

    static func askWhy(_ question: String, context: String) -> [LLMMessage] {
        [.system(tutorPersona), .user("Context from my lesson:\n\(context)\n\nMy question: \(question)\nAnswer in English in under 100 words.")]
    }

    // MARK: Role-play

    static func roleplaySystem(partner: ConversationActivity.Partner, roleplay: ConversationActivity.Roleplay, dialect: Dialect) -> String {
        """
        You are role-playing \(roleplay.persona)
        Setting: \(roleplay.setting)
        You are talking with a beginner learning \(dialect == .south ? "Southern (Saigon)" : "Northern (Hà Nội)") Vietnamese.
        The learner's goals: \(roleplay.goals.joined(separator: "; ")).

        Rules:
        - Stay in character as \(partner.name). Speak simple, natural Vietnamese with correct tone marks.
        - One or two short sentences per reply. Nudge the conversation toward the learner's goals.
        - If the learner writes English or is stuck, answer in simple Vietnamese and keep going.
        - Always answer in exactly this format, nothing else:
        VI: <your reply in Vietnamese>
        EN: <English translation of your reply>
        FIX: <if the learner's last message had a mistake in words, tone marks or grammar: the corrected Vietnamese sentence, then " — " and a short English explanation. Otherwise: NONE>
        - When every goal is reached, say a natural goodbye and add a last line: DONE
        """
    }

    static let roleplayHintRequest = """
    (Out of character) Suggest one short thing I could say next in Vietnamese to move toward my goals. \
    Answer in exactly this format:
    VI: <the sentence>
    EN: <its translation>
    FIX: NONE
    """

    struct RoleplayReply: Hashable {
        var vi: String
        var en: String
        var fix: String?
        var done: Bool
    }

    static func parseRoleplay(_ text: String) -> RoleplayReply {
        var vi = "", en = "", fix: String?, done = false
        var current: String?
        for rawLine in text.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            let upper = line.uppercased()
            if upper == "DONE" { done = true; continue }
            if upper.hasPrefix("VI:") { current = "vi"; vi = String(line.dropFirst(3)).trimmingCharacters(in: .whitespaces); continue }
            if upper.hasPrefix("EN:") { current = "en"; en = String(line.dropFirst(3)).trimmingCharacters(in: .whitespaces); continue }
            if upper.hasPrefix("FIX:") {
                current = "fix"
                let value = String(line.dropFirst(4)).trimmingCharacters(in: .whitespaces)
                fix = value.uppercased().hasPrefix("NONE") || value.isEmpty ? nil : value
                continue
            }
            guard !line.isEmpty else { continue }
            switch current {
            case "vi": vi += " " + line
            case "en": en += " " + line
            case "fix": if fix != nil { fix! += " " + line }
            default: vi += (vi.isEmpty ? "" : " ") + line
            }
        }
        if vi.isEmpty { vi = text.trimmingCharacters(in: .whitespacesAndNewlines) }
        return RoleplayReply(vi: vi, en: en, fix: fix, done: done)
    }

    // MARK: Lesson generation

    static func generateLesson(topic: String, level: String, dialect: Dialect, id: String, order: Int) -> [LLMMessage] {
        let sample = """
        {
          "schemaVersion": 1,
          "id": "\(id)",
          "order": \(order),
          "title": { "vi": "Ở quán cà phê", "en": "At the café" },
          "summary": "Order drinks and pay.",
          "icon": "cup.and.saucer",
          "accent": "clay",
          "glossary": { "cà phê": "coffee", "sữa": "milk", "đá": "ice", "sửa": "to repair" },
          "activities": [
            { "type": "phrasebook", "id": "\(id)-phrases", "phrases": [
              { "vi": "Cho tôi một ly cà phê sữa đá.", "en": "An iced milk coffee, please.",
                "words": [{ "vi": "cho tôi", "en": "give me" }, { "vi": "ly", "en": "glass" }, { "vi": "cà phê", "en": "coffee" }, { "vi": "sữa", "en": "milk" }, { "vi": "đá", "en": "ice" }] } ] },
            { "type": "vocab", "id": "\(id)-vocab", "cards": [
              { "vi": "sữa", "en": "milk", "example": "Cà phê sữa đá.", "exampleEn": "Iced milk coffee." } ] },
            { "type": "quiz", "id": "\(id)-quiz", "questions": [
              { "ask": { "vi": "Chọn nghĩa đúng", "en": "Pick the meaning" }, "prompt": "đá", "audio": "đá",
                "options": ["ice", "milk", "sugar", "tea"], "answer": 0, "note": "đá = ice (also: stone; to kick)." } ] },
            { "type": "conversation", "id": "\(id)-talk", "partner": { "name": "Anh Tuấn", "place": "quán cà phê", "initial": "T" },
              "turns": [ { "partner": { "vi": "Em uống gì?", "en": "What would you like to drink?" },
                           "user": { "vi": "Cho em một ly cà phê sữa đá.", "en": "An iced milk coffee, please." } } ],
              "roleplay": { "persona": "Tuấn, a relaxed barista", "setting": "A small café", "goals": ["Order a drink", "Pay"], "opening": "Em uống gì?" } },
            { "type": "spotError", "id": "\(id)-spot", "items": [
              { "words": ["Cà", "phê", "sửa", "đá"], "punct": ".", "index": 2, "correct": "sữa", "wrongMeaning": "to repair",
                "literal": "“Coffee repair ice”", "en": "Iced milk coffee." } ] },
            { "type": "buildSentence", "id": "\(id)-build", "items": [
              { "en": "Iced milk coffee.", "vi": "Cà phê sữa đá.", "answer": ["Cà", "phê", "sữa", "đá"], "distractors": ["sửa", "đà"] } ] }
          ]
        }
        """
        let system = """
        You write lesson packs for a Vietnamese learning app. You output ONLY valid JSON (no markdown, no comments) \
        that follows exactly the structure of the example below. Every Vietnamese word must have correct tone marks. \
        Use \(dialect == .south ? "Southern (Saigon)" : "Northern (Hà Nội)") vocabulary; for phrases that differ in the other dialect, \
        add "south" (and "southWords") to phrasebook entries. Spot-the-error items must use a real word with a wrong tone \
        whose meaning differs, and buildSentence distractors must be real tone twins of answer words. Quiz "answer" is the \
        zero-based index of the correct option. Every word used in buildSentence answers and distractors must appear in the glossary.

        Example:
        \(sample)
        """
        let user = """
        Write a new pack about: \(topic)
        Level: \(level).
        Use id "\(id)" and order \(order); prefix activity ids with "\(id)-".
        Include: phrasebook (6 phrases), vocab (6 cards), quiz (5 questions), conversation (3 turns, with roleplay), \
        spotError (3 items), buildSentence (2 items). Pick a fitting SF Symbol name for "icon".
        """
        return [.system(system), .user(user)]
    }
}
