import Foundation

/// Fetches lesson packs from the network.
enum LessonDownloader {
    /// Downloads a pack, an array of packs, or a catalog `{"packs": ["url", …]}` / `{"packs": [{…}]}`.
    static func fetch(_ urlString: String, into store: ContentStore) async throws -> [LessonPack] {
        guard let url = URL(string: urlString.trimmingCharacters(in: .whitespacesAndNewlines)),
              let scheme = url.scheme?.lowercased(), scheme == "https" || scheme == "http" else {
            throw LLMError(message: "Enter a full http(s) URL to a .json lesson pack.")
        }
        let data = try await download(url)

        // A catalog of URLs: download each entry.
        struct URLCatalog: Decodable { var packs: [String] }
        if let catalog = try? JSONDecoder().decode(URLCatalog.self, from: data) {
            var installed: [LessonPack] = []
            for entry in catalog.packs {
                guard let packURL = URL(string: entry, relativeTo: url)?.absoluteURL else { continue }
                installed += try store.install(data: try await download(packURL))
            }
            return installed
        }
        return try store.install(data: data)
    }

    private static func download(_ url: URL) async throws -> Data {
        let (data, response) = try await URLSession.shared.data(from: url)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw LLMError(message: "Download failed with status \(http.statusCode) for \(url.lastPathComponent).")
        }
        return data
    }
}

/// Asks the configured LLM to write a lesson pack, then validates it.
enum LessonGenerator {
    static func slug(_ topic: String) -> String {
        let folded = Tone.stripTone(topic).lowercased()
            .replacingOccurrences(of: "đ", with: "d")
            .folding(options: [.diacriticInsensitive], locale: .init(identifier: "vi"))
        let slug = folded.map { $0.isASCII && ($0.isLetter || $0.isNumber) ? $0 : "-" }
        let collapsed = String(slug).split(separator: "-").joined(separator: "-")
        return String(collapsed.prefix(32))
    }

    static func generate(topic: String, level: String, dialect: Dialect, llm: LLMService, store: ContentStore,
                         progress: @escaping (String) -> Void) async throws -> LessonPack {
        let id = "gen-\(slug(topic).isEmpty ? "lesson" : slug(topic))-\(Int(Date().timeIntervalSince1970) % 100_000)"
        var messages = TutorPrompts.generateLesson(topic: topic, level: level, dialect: dialect, id: id, order: store.nextOrder)
        var lastError = ""

        for attempt in 1...2 {
            progress(attempt == 1 ? "Writing the lesson…" : "Fixing problems and trying again…")
            var text = ""
            for try await delta in try llm.stream(messages, temperature: 0.4) {
                text += delta
                progress("Writing the lesson… \(text.count) characters")
            }
            guard let json = LLMJSON.extract(text), let data = json.data(using: .utf8) else {
                lastError = text.contains("{")
                    ? "The reply was cut off before the JSON ended. The model's context window is probably too small; use one with 8k+ tokens or a stronger model."
                    : "The model did not return JSON."
                messages += [.assistant(text), .user("That was not valid JSON. Reply with only the JSON object.")]
                continue
            }
            do {
                var packs = try ContentStore.decodePacks(from: data)
                guard var pack = packs.first else { throw ContentStore.ImportError.empty }
                pack.id = id
                pack.order = store.nextOrder
                pack.requires = nil
                pack.schemaVersion = LessonPack.currentSchemaVersion
                packs = [pack]
                let issues = LessonValidator.validate(pack)
                guard issues.isEmpty else {
                    lastError = issues.compactMap(\.errorDescription).joined(separator: "; ")
                    messages += [.assistant(json), .user("Fix these problems and reply with only the corrected JSON: \(lastError)")]
                    continue
                }
                progress("Saving…")
                try store.install(pack: pack)
                return pack
            } catch {
                lastError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                messages += [.assistant(json), .user("The JSON did not match the format: \(lastError). Reply with only the corrected JSON.")]
            }
        }
        throw LLMError(message: "The model's lesson didn't pass validation: \(lastError)")
    }
}
