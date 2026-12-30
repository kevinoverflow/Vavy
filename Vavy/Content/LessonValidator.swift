import Foundation

/// Checks a decoded pack for problems that decoding alone cannot catch
/// (indices out of range, empty lists, duplicate ids).
enum LessonValidator {
    struct Issue: Error, LocalizedError, Hashable {
        var path: String
        var message: String
        var errorDescription: String? { "\(path): \(message)" }
    }

    static func validate(_ pack: LessonPack) -> [Issue] {
        var issues: [Issue] = []
        func fail(_ path: String, _ message: String) { issues.append(Issue(path: path, message: message)) }

        if pack.schemaVersion > LessonPack.currentSchemaVersion {
            fail("schemaVersion", "Version \(pack.schemaVersion) is newer than this app supports (\(LessonPack.currentSchemaVersion)).")
        }
        if pack.id.isEmpty || pack.id.contains(where: { !($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") }) {
            fail("id", "Use letters, digits, “-” or “_” only.")
        }
        if pack.title.vi.trimmingCharacters(in: .whitespaces).isEmpty { fail("title.vi", "Title is empty.") }
        if pack.activities.isEmpty { fail("activities", "A pack needs at least one activity.") }
        if pack.requires?.contains(pack.id) == true { fail("requires", "A pack cannot require itself.") }

        var seen = Set<String>()
        for (n, activity) in pack.activities.enumerated() {
            let base = "activities[\(n)] (\(activity.id))"
            if !seen.insert(activity.id).inserted { fail(base, "Duplicate activity id.") }
            if activity.itemCount == 0 { fail(base, "Has no items.") }

            switch activity {
            case .quiz(let quiz):
                for (i, q) in quiz.questions.enumerated() {
                    if q.options.count < 2 { fail("\(base).questions[\(i)]", "Needs at least two options.") }
                    if !q.options.indices.contains(q.answer) {
                        fail("\(base).questions[\(i)].answer", "Index \(q.answer) is outside the \(q.options.count) options.")
                    }
                }
            case .spotError(let spot):
                for (i, item) in spot.items.enumerated() {
                    if !item.words.indices.contains(item.index) {
                        fail("\(base).items[\(i)].index", "Index \(item.index) is outside the \(item.words.count) words.")
                    } else if Syllables.normalize(item.words[item.index]) == Syllables.normalize(item.correct) {
                        fail("\(base).items[\(i)].correct", "The correct word is the same as the wrong one.")
                    }
                }
            case .buildSentence(let build):
                for (i, item) in build.items.enumerated() where item.answer.isEmpty {
                    fail("\(base).items[\(i)].answer", "Answer is empty.")
                }
            case .toneExplorer(let tones):
                if Set(tones.words.map(\.word)).count != tones.words.count { fail("\(base).words", "Duplicate words.") }
            case .phrasebook(let book):
                for (i, p) in book.phrases.enumerated() where p.words.isEmpty {
                    fail("\(base).phrases[\(i)].words", "Add a word-by-word gloss.")
                }
            case .vocab, .conversation:
                break
            }
        }
        return issues
    }

    /// Turns a DecodingError into a message that names the failing JSON path.
    static func describe(_ error: Error) -> String {
        guard let decoding = error as? DecodingError else { return error.localizedDescription }
        func path(_ keys: [CodingKey]) -> String {
            let p = keys.map { $0.intValue.map { "[\($0)]" } ?? ".\($0.stringValue)" }.joined()
            return p.hasPrefix(".") ? String(p.dropFirst()) : (p.isEmpty ? "root" : p)
        }
        switch decoding {
        case .keyNotFound(let key, let ctx): return "\(path(ctx.codingPath + [key])): missing required field."
        case .typeMismatch(let type, let ctx): return "\(path(ctx.codingPath)): expected \(type)."
        case .valueNotFound(let type, let ctx): return "\(path(ctx.codingPath)): expected \(type), found null."
        case .dataCorrupted(let ctx):
            let underlying = (ctx.underlyingError as NSError?)?.userInfo[NSDebugDescriptionErrorKey] as? String
            return "\(path(ctx.codingPath)): \(underlying ?? ctx.debugDescription)"
        @unknown default: return error.localizedDescription
        }
    }
}
