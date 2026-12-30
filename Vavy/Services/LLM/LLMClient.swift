import Foundation

enum LLMProviderKind: String, CaseIterable, Identifiable, Codable {
    case off
    case appleOnDevice
    case openAICompatible

    var id: String { rawValue }
    var label: String {
        switch self {
        case .off: "Off"
        case .appleOnDevice: "Apple Intelligence (on-device)"
        case .openAICompatible: "OpenAI-compatible API"
        }
    }
}

struct LLMMessage: Hashable, Codable, Sendable {
    enum Role: String, Codable, Sendable { case system, user, assistant }
    var role: Role
    var content: String

    static func system(_ text: String) -> LLMMessage { LLMMessage(role: .system, content: text) }
    static func user(_ text: String) -> LLMMessage { LLMMessage(role: .user, content: text) }
    static func assistant(_ text: String) -> LLMMessage { LLMMessage(role: .assistant, content: text) }
}

enum LLMAvailability: Equatable {
    case available
    case unavailable(String)

    var isAvailable: Bool { self == .available }
    var message: String? { if case .unavailable(let m) = self { m } else { nil } }
}

struct LLMError: LocalizedError {
    var message: String
    var errorDescription: String? { message }
}

/// A chat model the app can talk to. Implementations stream text deltas.
protocol LLMClient {
    var displayName: String { get }
    func availability() async -> LLMAvailability
    func stream(_ messages: [LLMMessage], temperature: Double?) -> AsyncThrowingStream<String, Error>
}

extension LLMClient {
    /// Collects the full response.
    func complete(_ messages: [LLMMessage], temperature: Double? = nil) async throws -> String {
        var text = ""
        for try await delta in stream(messages, temperature: temperature) { text += delta }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

enum LLMJSON {
    /// Pulls the outermost JSON object or array out of a model response (which may be wrapped in prose or code fences).
    static func extract(_ text: String) -> String? {
        guard let start = text.firstIndex(where: { $0 == "{" || $0 == "[" }) else { return nil }
        let open = text[start], close: Character = open == "{" ? "}" : "]"
        var depth = 0, inString = false, escaped = false
        var i = start
        while i < text.endIndex {
            let c = text[i]
            if inString {
                if escaped { escaped = false } else if c == "\\" { escaped = true } else if c == "\"" { inString = false }
            } else if c == "\"" {
                inString = true
            } else if c == open {
                depth += 1
            } else if c == close {
                depth -= 1
                if depth == 0 { return String(text[start...i]) }
            }
            i = text.index(after: i)
        }
        return nil
    }
}
