import AVFoundation
import Foundation

nonisolated extension Tone {
    func spoken(in dialect: Dialect) -> Tone {
        dialect == .south && self == .nga ? .hoi : self
    }

    func guide(in dialect: Dialect) -> [Double?] {
        let values = spoken(in: dialect).referenceContour
        let first = values.compactMap { $0 }.first ?? 0
        return values.map { $0.map { $0 - first } }
    }
}

nonisolated struct VoiceProfile: Codable, Hashable, Sendable {
    let medianHz: Double
    let range: Double

    init?(_ track: [PitchSample]) {
        let values = track.compactMap(\.hz).filter { $0 > 0 }.sorted()
        guard values.count >= 35, let mid = PitchMath.median(values) else { return nil }
        let span = PitchMath.semitones(values[values.count * 9 / 10], relativeTo: values[values.count / 10])
        guard (2...20).contains(span) else { return nil }
        medianHz = mid
        range = span
    }
}

/// A voiced nucleus, trimmed before time normalization. Interior gaps carry information,
/// but a missing pitch estimate alone cannot establish a glottal stop.
nonisolated struct ToneSample: Hashable, Sendable {
    let contour: [Double?]
    let duration: Double
    let coverage: Double
    let register: Double?

    init?(track: [PitchSample], profile: VoiceProfile? = nil) {
        // Reject octave jumps and isolated detections outside a voiced run.
        guard let center = PitchMath.median(track.compactMap(\.hz)), center > 0 else { return nil }
        let clean = track.indices.map { i -> PitchSample in
            let sample = track[i]
            guard let hz = sample.hz, hz > 0,
                  abs(PitchMath.semitones(hz, relativeTo: center)) < 9,
                  [i - 1, i + 1].contains(where: { j in
                      guard track.indices.contains(j), let neighbor = track[j].hz else { return false }
                      return abs(PitchMath.semitones(neighbor, relativeTo: hz)) < 4
                  }) else { return PitchSample(time: sample.time, hz: nil) }
            return sample
        }
        let voiced = clean.filter { $0.hz != nil }
        guard voiced.count >= 5, let start = voiced.first?.time, let last = voiced.last?.time,
              let mid = PitchMath.median(voiced.compactMap(\.hz)) else { return nil }
        let hop = min(0.03, max(0.005, track[1].time - track[0].time))
        let end = last + hop
        duration = end - start
        guard duration >= 0.09, duration < 2 else { return nil }
        coverage = min(1, Double(voiced.count) * hop / duration)
        guard coverage > 0.45 else { return nil }
        let scale = profile.map { min(1.35, max(0.75, 7 / $0.range)) } ?? 1
        register = profile.map { PitchMath.semitones(mid, relativeTo: $0.medianHz) }
        contour = PitchMath.contour(clean, from: start, to: end, reference: mid)
            .map { $0.map { $0 * scale } }
        let points = contour.compactMap { $0 }
        guard points.count >= 3, points.allSatisfy({ abs($0) < 14 }),
              !zip(points, points.dropFirst()).contains(where: { abs($0 - $1) > 10 }) else { return nil }
    }

    init(contour: [Double?], duration: Double, coverage: Double) {
        self.contour = contour
        self.duration = duration
        self.coverage = coverage
        register = nil
    }

    /// The same feature names, timing units and pitch normalization are used by Create ML and iOS.
    func features(for target: Tone, dialect: Dialect) -> [String: Double] {
        let tone = target.spoken(in: dialect)
        var row = ["seconds": duration, "coverage": coverage, "south": dialect == .south ? 1.0 : 0]
        for (i, t) in Tone.allCases.enumerated() { row["tone\(i)"] = t == tone ? 1 : 0 }
        for (i, value) in contour.enumerated() {
            row["pitch\(i)"] = value ?? 0
            row["gap\(i)"] = value == nil ? 1 : 0
        }
        let pairs = zip(contour, tone.guide(in: dialect)).compactMap { a, b -> Double? in
            guard let a, let b else { return nil }
            return abs(a - b)
        }
        row["distance"] = pairs.reduce(0, +) / Double(max(1, pairs.count))
        return row
    }

    static func read(_ url: URL) throws -> ToneSample? {
        let file = try AVAudioFile(forReading: url)
        guard file.length > 0, file.length < 2_000_000,
              let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)) else { return nil }
        try file.read(into: buffer)
        guard let channel = buffer.floatChannelData?[0] else { return nil }
        let detector = PitchDetector()
        let pcm = UnsafeBufferPointer(start: channel, count: Int(buffer.frameLength))
        return ToneSample(track: detector.process(pcm, inputRate: file.processingFormat.sampleRate))
    }
}

nonisolated struct ToneAdvice: Hashable, Sendable {
    let shape: Int
    let timing: Int?
    let tip: String?
    let modelFit: Int?

    init(sample: ToneSample, tone: Tone, dialect: Dialect, isolated: Bool, modelFit: Int?) {
        self.modelFit = modelFit
        let spoken = tone.spoken(in: dialect)
        let distance = sample.features(for: tone, dialect: dialect)["distance"] ?? 0
        shape = max(0, 100 - Int((distance * 20).rounded()))
        let maxTime = spoken == .nang ? 0.38 : 0.75
        let extra = max(0, sample.duration - maxTime) + max(0, 0.14 - sample.duration)
        timing = isolated ? max(0, 100 - Int(extra * 170)) : nil
        let points = sample.contour.compactMap { $0 }
        let end = points.last ?? 0
        let bottom = points.min() ?? 0
        let high = points.max() ?? 0
        switch spoken {
        case .ngang where high - bottom > 2.5:
            tip = "Your pitch moved around. Hold it steady through the vowel."
        case .sac where end < 2, .nga where end < 2:
            tip = "The ending stayed low. Start comfortably and lift the pitch through the vowel."
        case .sac where end > 8:
            tip = "The rise was steep. Try a gentler lift."
        case .huyen where end > -1.5, .nang where end > -1:
            tip = "The pitch barely fell. Let your voice drop toward the end."
        case .hoi where bottom > -1:
            tip = "The dip was hard to hear. Let your pitch sink before lifting it again."
        case .hoi where end - bottom < 1:
            tip = "I heard the dip. Bring your pitch back up at the end."
        case .nang where isolated && sample.duration > maxTime:
            tip = "That was quite long. Try a shorter, firmer ending."
        case .huyen where (sample.register ?? 0) > 3, .nang where (sample.register ?? 0) > 3:
            tip = "This was high for your voice. Try a lower, comfortable starting pitch."
        default:
            tip = isolated && extra > 0.1 ? "Try a shorter vowel and listen to the example again." : nil
        }
    }
}
