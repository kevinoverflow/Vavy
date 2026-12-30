import Foundation
import Observation

/// Builds the active LLM client from settings and exposes it to features.
@Observable
final class LLMService {
    static let apiKeyAccount = "llm.apiKey"

    private let settings: AppSettings
    private(set) var availability: LLMAvailability = .unavailable("Checking…")

    init(settings: AppSettings) {
        self.settings = settings
    }

    var apiKey: String {
        get { Keychain.read(Self.apiKeyAccount) ?? "" }
        set { Keychain.write(newValue, account: Self.apiKeyAccount); Task { await refresh() } }
    }

    /// The configured client, or nil when AI is off.
    var client: LLMClient? {
        switch settings.llmProvider {
        case .off: nil
        case .appleOnDevice: FoundationModelsClient()
        case .openAICompatible:
            OpenAICompatibleClient(baseURL: settings.llmBaseURL, apiKey: Keychain.read(Self.apiKeyAccount), model: settings.llmModel)
        }
    }

    var isReady: Bool { client != nil && availability.isAvailable }
    var temperature: Double { settings.llmTemperature }

    func refresh() async {
        guard let client else {
            availability = .unavailable("AI features are off. Choose a provider in Settings › AI.")
            return
        }
        availability = await client.availability()
    }

    /// Streams a reply from the active client, or throws a helpful error when AI isn't set up.
    func stream(_ messages: [LLMMessage], temperature: Double? = nil) throws -> AsyncThrowingStream<String, Error> {
        guard let client else { throw LLMError(message: "AI features are off. Choose a provider in Settings › AI.") }
        return client.stream(messages, temperature: temperature ?? settings.llmTemperature)
    }

    func complete(_ messages: [LLMMessage], temperature: Double? = nil) async throws -> String {
        guard let client else { throw LLMError(message: "AI features are off. Choose a provider in Settings › AI.") }
        return try await client.complete(messages, temperature: temperature ?? settings.llmTemperature)
    }
}
