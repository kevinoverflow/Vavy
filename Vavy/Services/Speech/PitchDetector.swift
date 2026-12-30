import Accelerate
import Foundation

/// A pitch sample: time from the start of recording and fundamental frequency (nil when unvoiced).
struct PitchSample: Sendable, Hashable {
    var time: Double
    var hz: Double?
}

/// YIN fundamental-frequency estimator on a 16 kHz mono stream.
/// Runs on the audio thread, so it is nonisolated and keeps all state private.
nonisolated final class PitchDetector: @unchecked Sendable {
    static let analysisRate: Double = 16_000
    private let frameSize = 640           // 40 ms window
    private let hopSize = 160             // 10 ms hop → 100 samples/s
    private let minHz: Double = 60
    private let maxHz: Double = 450
    private let threshold: Float = 0.30
    private let silenceRMS: Float = 0.008

    private var buffer: [Float] = []
    private var pending: [Float] = []     // raw input not yet decimated
    private var consumed = 0              // samples already dropped from the front of `buffer`
    private var resampleCarry: Double = 0

    /// Feeds raw microphone samples at `inputRate`; returns any new pitch samples.
    func process(_ samples: UnsafeBufferPointer<Float>, inputRate: Double) -> [PitchSample] {
        appendDownsampled(samples, inputRate: inputRate)
        var out: [PitchSample] = []
        while buffer.count >= frameSize {
            let time = Double(consumed + frameSize / 2) / Self.analysisRate
            out.append(PitchSample(time: time, hz: estimate(buffer, count: frameSize)))
            buffer.removeFirst(hopSize)
            consumed += hopSize
        }
        return out
    }

    // Suppress high harmonics before estimating the period. Keep filter state across tap buffers.
    private var low: Float = 0
    private var smooth: Float = 0

    private func push(_ sample: Float) {
        low += 0.22 * (sample - low)
        smooth += 0.22 * (low - smooth)
        buffer.append(smooth)
    }

    /// Convert to a common 16 kHz time base, including narrow-band headset inputs.
    private func appendDownsampled(_ samples: UnsafeBufferPointer<Float>, inputRate: Double) {
        let step = inputRate / Self.analysisRate
        guard step > 0 else { return }
        if step <= 1 {
            var pos = resampleCarry
            while pos < Double(samples.count) {
                push(samples[Int(pos)])
                pos += step
            }
            resampleCarry = pos - Double(samples.count)
            return
        }
        pending.append(contentsOf: samples)
        var pos = resampleCarry
        while pos + step <= Double(pending.count) {
            let start = Int(pos), end = Int(pos + step)
            var sum: Float = 0
            for i in start..<end { sum += pending[i] }
            push(sum / Float(max(end - start, 1)))
            pos += step
        }
        let used = Int(pos)
        pending.removeFirst(used)
        resampleCarry = pos - Double(used)
    }

    private func estimate(_ x: [Float], count n: Int) -> Double? {
        var rms: Float = 0
        x.withUnsafeBufferPointer { vDSP_rmsqv($0.baseAddress!, 1, &rms, vDSP_Length(n)) }
        guard rms > silenceRMS else { return nil }

        let minTau = Int(Self.analysisRate / maxHz)
        let maxTau = Int(Self.analysisRate / minHz)
        let window = n - maxTau
        guard window > 0 else { return nil }

        var diff = [Float](repeating: 0, count: maxTau + 1)
        x.withUnsafeBufferPointer { p in
            let base = p.baseAddress!
            var energy0: Float = 0
            vDSP_svesq(base, 1, &energy0, vDSP_Length(window))
            for tau in 1...maxTau {
                var energyTau: Float = 0, cross: Float = 0
                vDSP_svesq(base + tau, 1, &energyTau, vDSP_Length(window))
                vDSP_dotpr(base, 1, base + tau, 1, &cross, vDSP_Length(window))
                diff[tau] = energy0 + energyTau - 2 * cross
            }
        }
        // Cumulative mean normalized difference.
        var cmnd = [Float](repeating: 1, count: maxTau + 1)
        var running: Float = 0
        for tau in 1...maxTau {
            running += diff[tau]
            cmnd[tau] = running > 0 ? diff[tau] * Float(tau) / running : 1
        }
        var tau = minTau
        while tau < maxTau {
            if cmnd[tau] < threshold {
                while tau + 1 < maxTau && cmnd[tau + 1] < cmnd[tau] { tau += 1 }
                break
            }
            tau += 1
        }
        guard tau < maxTau, cmnd[tau] < threshold else { return nil }
        // Parabolic interpolation around the minimum.
        let s0 = cmnd[tau - 1], s1 = cmnd[tau], s2 = cmnd[min(tau + 1, maxTau)]
        let denom = 2 * (2 * s1 - s2 - s0)
        let shift = denom != 0 ? (s2 - s0) / denom : 0
        let period = Double(tau) + Double(shift)
        return period > 0 ? Self.analysisRate / period : nil
    }
}

nonisolated enum PitchMath {
    static func semitones(_ hz: Double, relativeTo ref: Double) -> Double { 12 * log2(hz / ref) }

    static func median(_ values: [Double]) -> Double? {
        guard !values.isEmpty else { return nil }
        let s = values.sorted()
        return s.count % 2 == 1 ? s[s.count / 2] : (s[s.count / 2 - 1] + s[s.count / 2]) / 2
    }

    /// Resamples a slice of the pitch track into `points` buckets of semitones relative to `reference`,
    /// shifted so the first voiced bucket starts at 0 (matching the reference contours).
    static func contour(_ samples: [PitchSample], from start: Double, to end: Double, reference: Double, points: Int = 5) -> [Double?] {
        let slice = samples.filter { $0.time >= start && $0.time <= end }
        guard end > start, !slice.isEmpty else { return Array(repeating: nil, count: points) }
        let width = (end - start) / Double(points)
        var buckets: [Double?] = (0..<points).map { i in
            let lo = start + Double(i) * width, hi = lo + width
            let voiced = slice.filter { $0.time >= lo && $0.time < hi }.compactMap(\.hz)
            return median(voiced).map { semitones($0, relativeTo: reference) }
        }
        if let first = buckets.compactMap({ $0 }).first {
            buckets = buckets.map { $0.map { $0 - first } }
        }
        return buckets
    }
}
