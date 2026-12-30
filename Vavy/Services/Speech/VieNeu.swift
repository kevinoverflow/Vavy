import Foundation

/// Keep preset names in sync with the bundled pack and mobile export.
nonisolated enum VieNeuVoice: String, CaseIterable, Identifiable {
    case myDuyen = "Mỹ Duyên"
    case doanTrang = "Đoan Trang"

    var id: String { "vieneu:" + rawValue }
    var label: String { rawValue + (self == .myDuyen ? " · Nam" : " · Bắc") }

    static func selected(_ identifier: String?, dialect: Dialect) -> Self? {
        guard let identifier else { return dialect == .south ? .myDuyen : .doanTrang }
        return allCases.first { $0.id == identifier }
    }
}

nonisolated struct VieNeuPack {
    static let bundled = VieNeuPack(bundle: .main)
    private let index: [String: [String: [Int]]]
    private let audio: Data

    init?(bundle: Bundle) {
        guard let manifest = bundle.url(forResource: "VieNeu", withExtension: "json"),
              let file = bundle.url(forResource: "VieNeu", withExtension: "audio"),
              let data = try? Data(contentsOf: manifest),
              let index = try? JSONDecoder().decode([String: [String: [Int]]].self, from: data),
              let audio = try? Data(contentsOf: file, options: .mappedIfSafe) else { return nil }
        self.index = index
        self.audio = audio
    }

    /// Keep punctuation and all diacritics. “ma”, “má” and “mã” must never share audio.
    static func key(_ text: String) -> String {
        text.lowercased().precomposedStringWithCanonicalMapping
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    private func range(_ text: String, voice: VieNeuVoice) -> Range<Int>? {
        guard let entry = index[voice.rawValue]?[Self.key(text)], entry.count == 2,
              entry[0] >= 0, entry[1] > 0, entry[0] <= audio.count - entry[1] else { return nil }
        return entry[0]..<(entry[0] + entry[1])
    }

    func contains(_ text: String, voice: VieNeuVoice) -> Bool {
        range(text, voice: voice) != nil
    }

    func clip(_ text: String, voice: VieNeuVoice) -> Data? {
        range(text, voice: voice).map { audio.subdata(in: $0) }
    }
}
