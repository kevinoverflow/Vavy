import Foundation

/// The six Vietnamese tones. Tone data is linguistic fact rather than lesson content,
/// so it lives in code; lessons only reference tones through the words they contain.
nonisolated enum Tone: String, CaseIterable, Codable, Identifiable, Sendable {
    case ngang, huyen = "huyền", sac = "sắc", hoi = "hỏi", nga = "ngã", nang = "nặng"

    var id: String { rawValue }
    var name: String { rawValue }

    /// The combining mark that writes this tone (nil for ngang).
    var combiningMark: Character? {
        switch self {
        case .ngang: nil
        case .huyen: "\u{0300}"
        case .sac: "\u{0301}"
        case .hoi: "\u{0309}"
        case .nga: "\u{0303}"
        case .nang: "\u{0323}"
        }
    }

    var markLabel: String {
        switch self {
        case .ngang: "no mark"
        case .huyen: "grave ` · à"
        case .sac: "acute ´ · á"
        case .hoi: "hook above · ả"
        case .nga: "tilde ~ · ã"
        case .nang: "dot below · ạ"
        }
    }

    var shortMark: String {
        switch self {
        case .ngang: "a"
        case .huyen: "à"
        case .sac: "á"
        case .hoi: "ả"
        case .nga: "ã"
        case .nang: "ạ"
        }
    }

    var contourCode: String {
        switch self {
        case .ngang: "33 · level"
        case .huyen: "21 · falling"
        case .sac: "35 · rising"
        case .hoi: "313 · dipping"
        case .nga: "3ʔ5 · broken"
        case .nang: "21ʔ · heavy"
        }
    }

    var description: String {
        switch self {
        case .ngang: "Level and mid-high. Hold your voice flat and steady."
        case .huyen: "Low and gently falling, relaxed and a little breathy."
        case .sac: "Rises sharply, like a surprised “huh?”."
        case .hoi: "Dips low, then comes back up, like a doubtful “hmm?”."
        case .nga: "Rises with a catch in the throat, broken in the middle."
        case .nang: "Low, short and heavy, cut off by a glottal stop."
        }
    }

    /// Short coaching line shown when a learner misses this tone.
    var fixTip: String {
        switch self {
        case .ngang: "Hold one flat, steady pitch for the whole syllable."
        case .huyen: "Start a little low and let your voice sink gently, without any rise."
        case .sac: "Start mid and keep rising to the very end, even through a final consonant."
        case .hoi: "Dip down first, then let the pitch come back up at the end."
        case .nga: "Rise, break with a tiny catch in your throat, then jump higher."
        case .nang: "Drop low and stop abruptly, as if cut off."
        }
    }

    /// Reference pitch contour in semitones relative to the speaker's mid pitch, 5 samples.
    /// `nil` marks a glottal break.
    var referenceContour: [Double?] {
        switch self {
        case .ngang: [0, 0.2, 0, -0.2, 0]
        case .huyen: [0, -1.3, -2.6, -3.9, -5.2]
        case .sac: [0, 1.3, 2.6, 4.0, 5.3]
        case .hoi: [0, -2.0, -3.2, -1.8, 0.3]
        case .nga: [0, -2.5, nil, -0.5, 5.0]
        case .nang: [-1.0, -2.0, -3.0, -3.8, nil]
        }
    }

    // MARK: - Detection

    private static let markToTone: [Unicode.Scalar: Tone] = [
        "\u{0300}": .huyen, "\u{0301}": .sac, "\u{0309}": .hoi, "\u{0303}": .nga, "\u{0323}": .nang,
        // Legacy Vietnamese tone marks occasionally produced by older keyboards.
        "\u{0340}": .huyen, "\u{0341}": .sac,
    ]

    /// Detects the tone of one written syllable from its diacritics.
    static func of(_ syllable: String) -> Tone {
        for scalar in syllable.decomposedStringWithCanonicalMapping.unicodeScalars {
            if let tone = markToTone[scalar] { return tone }
        }
        return .ngang
    }

    /// Removes only the tone mark, keeping vowel quality marks (â, ă, ê, ô, ơ, ư, đ).
    static func stripTone(_ text: String) -> String {
        let scalars = text.decomposedStringWithCanonicalMapping.unicodeScalars.filter { markToTone[$0] == nil }
        var out = String.UnicodeScalarView()
        out.append(contentsOf: scalars)
        return String(out).precomposedStringWithCanonicalMapping
    }
}

/// Splits Vietnamese text into syllables, dropping punctuation.
nonisolated enum Syllables {
    static func split(_ text: String) -> [String] {
        text.components(separatedBy: CharacterSet.whitespacesAndNewlines)
            .map { $0.trimmingCharacters(in: CharacterSet.punctuationCharacters.union(.symbols)) }
            .filter { !$0.isEmpty }
    }

    /// Normalized form used for comparisons: lower-cased, NFC.
    static func normalize(_ syllable: String) -> String {
        syllable.lowercased().precomposedStringWithCanonicalMapping
    }
}

nonisolated enum Dialect: String, Codable, CaseIterable, Identifiable, Sendable {
    case north, south
    var id: String { rawValue }
    var label: String { self == .north ? "Bắc · Hà Nội" : "Nam · Sài Gòn" }
    var shortLabel: String { self == .north ? "Bắc (Hà Nội)" : "Nam (Sài Gòn)" }
}

