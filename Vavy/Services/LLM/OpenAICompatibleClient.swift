import Foundation

/// Any server that speaks the OpenAI Chat Completions API: OpenAI, OpenRouter, Groq,
/// Together, Mistral, Ollama, LM Studio, vLLM and others.
struct OpenAICompatibleClient: LLMClient {
    var baseURL: String
    var apiKey: String?
    var model: String
    var session: URLSession = .shared

    var displayName: String { model }

    struct Preset: Identifiable, Hashable {
        var id: String
        var name: String
        var baseURL: String
        var model: String
        var needsKey: Bool
    }

    static let presets: [Preset] = [
        Preset(id: "openai", name: "OpenAI", baseURL: "https://api.openai.com/v1", model: "gpt-4o-mini", needsKey: true),
        Preset(id: "openrouter", name: "OpenRouter", baseURL: "https://openrouter.ai/api/v1", model: "openai/gpt-4o-mini", needsKey: true),
        Preset(id: "groq", name: "Groq", baseURL: "https://api.groq.com/openai/v1", model: "llama-3.3-70b-versatile", needsKey: true),
        Preset(id: "mistral", name: "Mistral", baseURL: "https://api.mistral.ai/v1", model: "mistral-small-latest", needsKey: true),
        Preset(id: "ollama", name: "Ollama (local)", baseURL: "http://localhost:11434/v1", model: "qwen2.5:7b", needsKey: false),
        Preset(id: "lmstudio", name: "LM Studio (local)", baseURL: "http://localhost:1234/v1", model: "local-model", needsKey: false),
        Preset(id: "custom", name: "Custom", baseURL: "", model: "", needsKey: false),
    ]

    private func endpoint(_ path: String) throws -> URL {
        var base = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        while base.hasSuffix("/") { base.removeLast() }
        guard let url = URL(string: base + path), url.scheme?.hasPrefix("http") == true else {
            throw LLMError(message: "The base URL “\(baseURL)” is not valid. It should look like https://api.openai.com/v1")
        }
        return url
    }

    private func request(_ path: String, method: String = "GET", body: Data? = nil) throws -> URLRequest {
        var request = URLRequest(url: try endpoint(path))
        request.httpMethod = method
        request.timeoutInterval = 90
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let apiKey, !apiKey.isEmpty {
            request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        }
        // OpenRouter asks apps to identify themselves; other servers ignore these.
        request.setValue("Vavy", forHTTPHeaderField: "X-Title")
        request.httpBody = body
        return request
    }

    func availability() async -> LLMAvailability {
        if model.trimmingCharacters(in: .whitespaces).isEmpty { return .unavailable("Choose a model name in AI settings.") }
        do { _ = try endpoint("/chat/completions") } catch { return .unavailable(error.localizedDescription) }
        return .available
    }

    func stream(_ messages: [LLMMessage], temperature: Double?) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    var payload: [String: Any] = [
                        "model": model,
                        "stream": true,
                        "messages": messages.map { ["role": $0.role.rawValue, "content": $0.content] },
                    ]
                    if let temperature { payload["temperature"] = temperature }
                    let body = try JSONSerialization.data(withJSONObject: payload)
                    let (bytes, response) = try await session.bytes(for: request("/chat/completions", method: "POST", body: body))
                    let status = (response as? HTTPURLResponse)?.statusCode ?? 0

                    if !(200..<300).contains(status) {
                        var raw = ""
                        for try await line in bytes.lines { raw += line }
                        throw LLMError(message: Self.errorMessage(status: status, body: raw))
                    }

                    var nonStreamBody = ""
                    for try await line in bytes.lines {
                        try Task.checkCancellation()
                        guard line.hasPrefix("data:") else {
                            nonStreamBody += line
                            continue
                        }
                        let data = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
                        if data == "[DONE]" { break }
                        if let delta = Self.delta(from: data) { continuation.yield(delta) }
                    }
                    // Some servers ignore "stream": true and reply with one JSON object.
                    if !nonStreamBody.isEmpty, let text = Self.fullMessage(from: nonStreamBody) {
                        continuation.yield(text)
                    }
                    continuation.finish()
                } catch is CancellationError {
                    continuation.finish()
                } catch let error as URLError {
                    continuation.finish(throwing: LLMError(message: Self.describe(error)))
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    /// Lists model ids from GET /models.
    func listModels() async throws -> [String] {
        let (data, response) = try await session.data(for: request("/models"))
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            throw LLMError(message: Self.errorMessage(status: status, body: String(decoding: data, as: UTF8.self)))
        }
        struct Models: Decodable { struct Model: Decodable { var id: String }; var data: [Model] }
        return try JSONDecoder().decode(Models.self, from: data).data.map(\.id).sorted()
    }

    private static func delta(from json: String) -> String? {
        struct Chunk: Decodable {
            struct Choice: Decodable { struct Delta: Decodable { var content: String? }; var delta: Delta? }
            var choices: [Choice]?
        }
        guard let data = json.data(using: .utf8), let chunk = try? JSONDecoder().decode(Chunk.self, from: data) else { return nil }
        return chunk.choices?.first?.delta?.content
    }

    private static func fullMessage(from json: String) -> String? {
        struct Reply: Decodable {
            struct Choice: Decodable { struct Message: Decodable { var content: String? }; var message: Message? }
            var choices: [Choice]?
        }
        guard let data = json.data(using: .utf8) else { return nil }
        return (try? JSONDecoder().decode(Reply.self, from: data))?.choices?.first?.message?.content
    }

    private static func errorMessage(status: Int, body: String) -> String {
        struct APIError: Decodable { struct Inner: Decodable { var message: String? }; var error: Inner? }
        let detail = (body.data(using: .utf8)).flatMap { try? JSONDecoder().decode(APIError.self, from: $0) }?.error?.message
        switch status {
        case 401, 403: return "The server rejected the API key (\(status)). \(detail ?? "")"
        case 404: return "Not found (404). Check the base URL and model name. \(detail ?? "")"
        case 429: return "Rate limited or out of credit (429). \(detail ?? "")"
        default: return "Server error \(status). \(detail ?? String(body.prefix(200)))"
        }
    }

    private static func describe(_ error: URLError) -> String {
        switch error.code {
        case .notConnectedToInternet: "You're offline."
        case .cannotConnectToHost, .cannotFindHost: "Can't reach the server. Check the base URL (for a local server, use your computer's address, not localhost, on a real device)."
        case .timedOut: "The server took too long to answer."
        case .appTransportSecurityRequiresSecureConnection: "Plain http is only allowed for local servers. Use https."
        default: error.localizedDescription
        }
    }
}
