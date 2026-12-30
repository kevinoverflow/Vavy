import Foundation
import FoundationModels

/// Apple's on-device model through the Foundation Models framework.
/// Each call starts a fresh session; earlier turns are replayed into the prompt.
struct FoundationModelsClient: LLMClient {
    var displayName: String { "Apple Intelligence" }

    func availability() async -> LLMAvailability {
        let model = SystemLanguageModel.default
        switch model.availability {
        case .available:
            if !model.supportsLocale(Locale(identifier: "vi_VN")) {
                return .unavailable("The on-device model does not support Vietnamese yet on this device. Use an OpenAI-compatible API instead.")
            }
            return .available
        case .unavailable(.deviceNotEligible):
            return .unavailable("This device does not support Apple Intelligence.")
        case .unavailable(.appleIntelligenceNotEnabled):
            return .unavailable("Turn on Apple Intelligence in Settings to use the on-device model.")
        case .unavailable(.modelNotReady):
            return .unavailable("The on-device model is still downloading. Try again later.")
        case .unavailable:
            return .unavailable("The on-device model is unavailable.")
        }
    }

    func stream(_ messages: [LLMMessage], temperature: Double?) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { continuation in
            let task = Task { @MainActor in
                do {
                    let instructions = messages.filter { $0.role == .system }.map(\.content).joined(separator: "\n\n")
                    let session = LanguageModelSession(instructions: instructions.isEmpty ? nil : instructions)
                    let options = GenerationOptions(temperature: temperature)
                    var previous = ""
                    for try await snapshot in session.streamResponse(to: Self.prompt(from: messages), options: options) {
                        let text = snapshot.content
                        if text.hasPrefix(previous) {
                            continuation.yield(String(text.dropFirst(previous.count)))
                        } else {
                            continuation.yield(text)
                        }
                        previous = text
                    }
                    continuation.finish()
                } catch let error as LanguageModelSession.GenerationError {
                    continuation.finish(throwing: LLMError(message: Self.describe(error)))
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    /// Flattens the conversation into one prompt; the last user message is the request.
    static func prompt(from messages: [LLMMessage]) -> String {
        let turns = messages.filter { $0.role != .system }
        guard turns.count > 1 else { return turns.last?.content ?? "" }
        let history = turns.dropLast().map { ($0.role == .user ? "Learner: " : "You: ") + $0.content }.joined(separator: "\n")
        return "Conversation so far:\n\(history)\n\nLearner: \(turns.last!.content)"
    }

    private static func describe(_ error: LanguageModelSession.GenerationError) -> String {
        switch error {
        case .exceededContextWindowSize: "The conversation is too long for the on-device model. Start a new one."
        case .guardrailViolation: "The on-device model declined to answer this."
        case .unsupportedLanguageOrLocale: "The on-device model does not support this language."
        case .rateLimited: "The on-device model is busy. Try again in a moment."
        default: error.localizedDescription
        }
    }
}
