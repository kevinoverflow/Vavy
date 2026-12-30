import AVFoundation
import Foundation

typealias Features = [String: Double]

/// Offline extraction for the research model. Input is mono 16 kHz, as in VietMDD.
struct Recording {
    let samples: [Float]
    let track: [PitchSample]

    init(_ samples: [Float]) {
        self.samples = samples
        track = samples.withUnsafeBufferPointer { PitchDetector().process($0, inputRate: 16_000) }
    }

    init(file: URL) throws {
        let file = try AVAudioFile(forReading: file)
        let format = file.processingFormat
        guard format.channelCount == 1, format.sampleRate == 16000, file.length > 0, file.length < 2_000_000,
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(file.length)) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        try file.read(into: buffer)
        self.init(Array(UnsafeBufferPointer(start: buffer.floatChannelData![0], count: Int(buffer.frameLength))))
    }

    var referenceHz: Double? { PitchMath.median(track.compactMap(\.hz)) }

    // Frame-level energy, periodicity at the YIN lag and first-difference energy ratio.
    // The latter is a proxy for high-frequency energy. None directly diagnoses glottal stops.
    private func frame(at time: Double, hz: Double) -> (db: Double, periodicity: Double, brightness: Double) {
        let center = Int((time * 16000).rounded())
        let lo = max(0, center - 320), hi = min(samples.count, center + 320)
        let lag = Int((16000 / hz).rounded())
        var power = 0.0, diff = 0.0, left = 0.0, right = 0.0, cross = 0.0
        for i in lo..<hi {
            let x = Double(samples[i])
            power += x * x
            if i > lo {
                let delta = x - Double(samples[i-1])
                diff += delta * delta
            }
            if i >= lo + lag {
                let y = Double(samples[i-lag])
                cross += x * y
                left += x * x
                right += y * y
            }
        }
        return (10 * log10(max(1e-12, power / Double(hi-lo))),
                cross / max(1e-12, sqrt(left * right)), diff / max(1e-12, power))
    }

    /// Reuse the original model's eligibility filter for a paired comparison.
    func measure(contextHz: Double?) -> Measurement? {
        guard let clip = ToneSample(track: track), let midpoint = referenceHz else { return nil }
        let voiced = track.filter { p in
            guard let hz = p.hz else { return false }
            return abs(PitchMath.semitones(hz, relativeTo: midpoint)) < 9
        }
        let f0 = voiced.map { PitchMath.semitones($0.hz!, relativeTo: midpoint) }
        let levels = voiced.map { frame(at: $0.time, hz: $0.hz!) }
        let power = levels.map(\.db)
        let periodicity = levels.map(\.periodicity)
        let brightness = levels.map(\.brightness)
        let n = f0.count
        let width = max(1, n / 3)
        func mean(_ x: [Double]) -> Double { x.reduce(0,+) / Double(x.count) }
        func edges(_ x: [Double]) -> (Double, Double, Double) {
            (PitchMath.median(Array(x.prefix(width)))!,
             PitchMath.median(Array(x[width..<(n-width)]))!,
             PitchMath.median(Array(x.suffix(width)))!)
        }
        let (a,b,c) = edges(f0)
        let (e0,e1,e2) = edges(power)
        let (r0,r1,r2) = edges(periodicity)
        let (h0,_,h2) = edges(brightness)
        let gaps = zip(voiced, voiced.dropFirst()).map { max(0, $1.time - $0.time - 0.01) }
        let changes = zip(f0, f0.dropFirst()).map { abs($1 - $0) }
        let sorted = f0.sorted()
        var values: Features = [
            "rise": c-a, "earlySlope": b-a, "lateSlope": c-b, "curvature": a+c-2*b,
            "span": sorted[9*n/10] - sorted[n/10],
            "valleyPosition": Double(f0.firstIndex(of: sorted[0])!) / Double(n-1),
            "frameVariation": PitchMath.median(changes)!,
            "largestGap": gaps.max()!, "powerRise": e2-e0, "powerDip": (e0+e2)/2-e1,
            "powerRange": power.max()! - power.min()!,
            "periodicity": mean(periodicity), "periodicityMin": periodicity.min()!,
            "periodicityRise": r2-r0, "periodicityDip": (r0+r2)/2-r1,
            "brightness": mean(brightness), "brightnessRise": h2-h0
        ]
        if let reference = contextHz {
            let register = PitchMath.semitones(midpoint, relativeTo: reference)
            values["register"] = register
            values["entry"] = register + a
            values["exit"] = register + c
        }
        precondition(values.values.allSatisfy(\.isFinite))
        return Measurement(clip: clip, values: values)
    }
}

struct Measurement {
    let clip: ToneSample
    let values: Features

    func features(_ tone: Tone, context: Bool) -> Features {
        var result = clip.features(for: tone, dialect: .north)
        for (key, value) in values where context || !["register", "entry", "exit"].contains(key) {
            result[key] = value
        }
        return result
    }
}
