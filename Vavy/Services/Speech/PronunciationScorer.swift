import Foundation

/// The outcome for one expected syllable.
nonisolated struct SyllableVerdict: Identifiable, Hashable {
    enum Status: Hashable {
        case correct
        case wrongTone(heard: String, heardTone: Tone)
        case wrongWord(heard: String)
        case missing
    }

    var id: Int
    var expected: String
    var status: Status
    /// The learner's pitch over this syllable (semitones, 5 samples), when it could be measured.
    var contour: [Double?]?

    var recognizedWord: String?
    var advice: ToneAdvice?
    var confidence: Float?

    var expectedTone: Tone { Tone.of(expected) }
    var isCorrect: Bool { status == .correct }
}

nonisolated struct PronunciationResult: Hashable {
    var verdicts: [SyllableVerdict]
    var heardText: String

    var rhythmTip: String?
    var uncertainty: String?
    var dialect: Dialect = .north
    var passed: Bool { uncertainty == nil && !verdicts.isEmpty && verdicts.allSatisfy(\.isCorrect) }
    var correctCount: Int { verdicts.filter(\.isCorrect).count }
    var focus: SyllableVerdict? { firstMiss ?? verdicts.first { $0.advice?.tip != nil } ?? verdicts.first }
    var firstMiss: SyllableVerdict? { verdicts.first { !$0.isCorrect } }
}

/// Compares what the recognizer heard with the expected line, syllable by syllable.
/// The recognizer writes tone marks, so a syllable heard with the right letters but a
/// different mark can be a tone error. Acoustic coaching is separate from progression.
nonisolated enum PronunciationScorer {
    static func score(expected: String, heard: HeardTranscript?, pitch: [PitchSample],
                      dialect: Dialect = .north, profile: VoiceProfile? = nil, issue: String? = nil,
                      predict: ((ToneSample, Tone, Dialect) -> Int?)? = nil) -> PronunciationResult {
        let target = Syllables.split(expected)
        let heardWords = timedSyllables(heard, pitch: pitch)
        let pairs = align(target.map(Syllables.normalize), heardWords.map { Syllables.normalize($0.text) })
        var uncertainty = issue
        if heardWords.isEmpty { uncertainty = uncertainty ?? "No clear words came through. Try again in a quieter place." }
        let isolated = target.count == 1 && heardWords.count == 1

        var verdicts: [SyllableVerdict] = []
        for (i, syllable) in target.enumerated() {
            guard let h = pairs[i] else {
                verdicts.append(SyllableVerdict(id: i, expected: syllable, status: .missing))
                continue
            }
            let word = heardWords[h]
            let e = Syllables.normalize(syllable), got = Syllables.normalize(word.text)
            let status: SyllableVerdict.Status
            let tone = Tone.of(e)
            let sameBase = Tone.stripTone(e) == Tone.stripTone(got)
            if let confidence = word.confidence, confidence < 0.25 {
                uncertainty = uncertainty ?? "I couldn’t make out “\(syllable)” clearly. Try again a little slower."
            }
            if e == got || (sameBase && tone.spoken(in: dialect) == Tone.of(got).spoken(in: dialect)) {
                status = .correct
            } else if sameBase {
                status = .wrongTone(heard: word.text, heardTone: Tone.of(word.text))
            } else {
                status = .wrongWord(heard: word.text)
            }
            // Only trust the recognizer’s own boundaries for connected speech.
            let slice = isolated ? pitch : (word.estimatedTime ? [] : pitch.filter {
                $0.time >= word.start && $0.time < word.start + word.duration
            })
            let sample = ToneSample(track: slice, profile: profile)
            let advice = sameBase ? sample.map {
                ToneAdvice(sample: $0, tone: tone, dialect: dialect, isolated: isolated,
                           modelFit: isolated ? predict?($0, tone, dialect) : nil)
            } : nil
            verdicts.append(SyllableVerdict(id: i, expected: syllable, status: status, contour: sample?.contour,
                                             recognizedWord: word.text, advice: advice, confidence: word.confidence))
        }
        let pause = zip(heardWords, heardWords.dropFirst()).first { left, right in
            !left.estimatedTime && !right.estimatedTime && right.start - left.start - left.duration > 0.8
        }
        let rhythm = pause.map { left, right in
            "There was a long pause between “\(left.text)” and “\(right.text)”. Try linking them if they belong together."
        }
        return PronunciationResult(verdicts: verdicts, heardText: heard?.text ?? "", rhythmTip: rhythm,
                                   uncertainty: uncertainty, dialect: dialect)
    }

    /// Splits recognizer segments into syllables with timings. When the recognizer gives no timings,
    /// spreads the voiced part of the recording evenly across the syllables.
    static func timedSyllables(_ heard: HeardTranscript?, pitch: [PitchSample]) -> [HeardWord] {
        guard let heard else { return [] }
        var out: [HeardWord] = []
        for w in heard.words {
            let parts = Syllables.split(w.text)
            guard !parts.isEmpty else { continue }
            let each = w.duration / Double(parts.count)
            for (k, p) in parts.enumerated() {
                out.append(HeardWord(text: p, start: w.start + Double(k) * each, duration: each, confidence: w.confidence, estimatedTime: parts.count > 1 || w.duration <= 0))
            }
        }
        if out.isEmpty {
            out = Syllables.split(heard.text).map { HeardWord(text: $0, start: 0, duration: 0, estimatedTime: true) }
        }
        if out.allSatisfy({ $0.duration == 0 }), !out.isEmpty {
            let voiced = pitch.filter { $0.hz != nil }
            if let first = voiced.first?.time, let last = voiced.last?.time, last > first {
                let each = (last - first) / Double(out.count)
                for i in out.indices {
                    out[i].start = first + Double(i) * each
                    out[i].duration = each
                }
            }
        }
        return out
    }

    /// Needleman–Wunsch alignment. Returns, for each expected index, the matched heard index.
    static func align(_ expected: [String], _ heard: [String]) -> [Int?] {
        let n = expected.count, m = heard.count
        let gap = 1.5
        func cost(_ a: String, _ b: String) -> Double {
            if a == b { return 0 }
            if Tone.stripTone(a) == Tone.stripTone(b) { return 1 }
            return 2.5
        }
        var dp = Array(repeating: Array(repeating: 0.0, count: m + 1), count: n + 1)
        for i in 0...n { dp[i][0] = Double(i) * gap }
        for j in 0...m { dp[0][j] = Double(j) * gap }
        if n > 0 && m > 0 {
            for i in 1...n {
                for j in 1...m {
                    dp[i][j] = min(dp[i - 1][j - 1] + cost(expected[i - 1], heard[j - 1]),
                                   dp[i - 1][j] + gap,
                                   dp[i][j - 1] + gap)
                }
            }
        }
        var result = [Int?](repeating: nil, count: n)
        var i = n, j = m
        while i > 0 && j > 0 {
            if dp[i][j] == dp[i - 1][j - 1] + cost(expected[i - 1], heard[j - 1]) {
                // A full mismatch counts as a substitution only if it is cheaper than two gaps.
                if cost(expected[i - 1], heard[j - 1]) < 2 * gap { result[i - 1] = j - 1 }
                i -= 1; j -= 1
            } else if dp[i][j] == dp[i - 1][j] + gap {
                i -= 1
            } else {
                j -= 1
            }
        }
        return result
    }
}
