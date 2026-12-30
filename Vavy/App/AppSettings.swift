import Foundation
import Observation

/// User preferences persisted in UserDefaults. The LLM API key lives in the Keychain instead.
@Observable
final class AppSettings {
    private let defaults: UserDefaults

    var voiceProfile: VoiceProfile? {
        didSet { defaults.set(voiceProfile.flatMap { try? JSONEncoder().encode($0) }, forKey: "speech.profile") }
    }

    var dailyGoal: Int { didSet { defaults.set(dailyGoal, forKey: Keys.dailyGoal) } }
    var dialect: Dialect { didSet { defaults.set(dialect.rawValue, forKey: Keys.dialect) } }
    /// Multiplier on the default speaking rate (0.5–1.2).
    var speechRate: Double { didSet { defaults.set(speechRate, forKey: Keys.speechRate) } }
    var voiceIdentifier: String? { didSet { defaults.set(voiceIdentifier, forKey: Keys.voice) } }
    var preferOnDeviceRecognition: Bool { didSet { defaults.set(preferOnDeviceRecognition, forKey: Keys.onDevice) } }
    var showEnglish: Bool { didSet { defaults.set(showEnglish, forKey: Keys.showEnglish) } }

    var llmProvider: LLMProviderKind { didSet { defaults.set(llmProvider.rawValue, forKey: Keys.llmProvider) } }
    var llmBaseURL: String { didSet { defaults.set(llmBaseURL, forKey: Keys.llmBaseURL) } }
    var llmModel: String { didSet { defaults.set(llmModel, forKey: Keys.llmModel) } }
    var llmTemperature: Double { didSet { defaults.set(llmTemperature, forKey: Keys.llmTemperature) } }
    var llmPreset: String { didSet { defaults.set(llmPreset, forKey: Keys.llmPreset) } }

    var lessonCatalogURL: String { didSet { defaults.set(lessonCatalogURL, forKey: Keys.catalogURL) } }
    var shakeForFeedback: Bool { didSet { defaults.set(shakeForFeedback, forKey: Keys.shakeFeedback) } }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        voiceProfile = defaults.data(forKey: "speech.profile").flatMap { try? JSONDecoder().decode(VoiceProfile.self, from: $0) }
        dailyGoal = defaults.object(forKey: Keys.dailyGoal) as? Int ?? 20
        dialect = Dialect(rawValue: defaults.string(forKey: Keys.dialect) ?? "") ?? .north
        speechRate = defaults.object(forKey: Keys.speechRate) as? Double ?? 0.85
        voiceIdentifier = defaults.string(forKey: Keys.voice)
        preferOnDeviceRecognition = defaults.object(forKey: Keys.onDevice) as? Bool ?? true
        showEnglish = defaults.object(forKey: Keys.showEnglish) as? Bool ?? true
        llmProvider = LLMProviderKind(rawValue: defaults.string(forKey: Keys.llmProvider) ?? "") ?? .appleOnDevice
        llmBaseURL = defaults.string(forKey: Keys.llmBaseURL) ?? "https://api.openai.com/v1"
        llmModel = defaults.string(forKey: Keys.llmModel) ?? "gpt-4o-mini"
        llmTemperature = defaults.object(forKey: Keys.llmTemperature) as? Double ?? 0.7
        llmPreset = defaults.string(forKey: Keys.llmPreset) ?? "openai"
        lessonCatalogURL = defaults.string(forKey: Keys.catalogURL) ?? ""
        shakeForFeedback = defaults.object(forKey: Keys.shakeFeedback) as? Bool ?? true
    }

    private enum Keys {
        static let dailyGoal = "dailyGoal"
        static let dialect = "dialect"
        static let speechRate = "speechRate"
        static let voice = "voiceIdentifier"
        static let onDevice = "preferOnDeviceRecognition"
        static let showEnglish = "showEnglish"
        static let llmProvider = "llm.provider"
        static let llmBaseURL = "llm.baseURL"
        static let llmModel = "llm.model"
        static let llmTemperature = "llm.temperature"
        static let llmPreset = "llm.preset"
        static let catalogURL = "lessons.catalogURL"
        static let shakeFeedback = "feedback.shake"
    }
}
