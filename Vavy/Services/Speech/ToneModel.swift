import CoreML
import Foundation

nonisolated struct SpeechReference: Codable {
    let word: String
    let dialect: Dialect
    let resource: String
    let speaker: String
    let source: String
    var url: URL? { Bundle.main.url(forResource: resource, withExtension: "wav") }

    static let all: [SpeechReference] = {
        guard let url = Bundle.main.url(forResource: "SpeechReferences", withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return [] }
        return (try? JSONDecoder().decode([SpeechReference].self, from: data)) ?? []
    }()

    static func find(_ word: String, _ dialect: Dialect) -> Self? {
        let key = Syllables.normalize(word)
        return all.first { $0.dialect == dialect && $0.word == key && $0.url != nil }
    }
}

/// A provisional match to an isolated tone, never a gate for XP or card scheduling.
@MainActor enum ToneModel {
    static let model: MLModel? = {
        guard let url = Bundle.main.url(forResource: "VietnameseToneFit", withExtension: "mlmodelc") else { return nil }
        return try? MLModel(contentsOf: url)
    }()

    static func fit(_ sample: ToneSample, _ tone: Tone, _ dialect: Dialect) -> Int? {
        guard let model,
              let input = try? MLDictionaryFeatureProvider(dictionary: sample.features(for: tone, dialect: dialect)),
              let value = try? model.prediction(from: input).featureValue(for: "fit")?.doubleValue,
              value.isFinite else { return nil }
        return Int((min(1, max(value, 0)) * 100).rounded())
    }
}
