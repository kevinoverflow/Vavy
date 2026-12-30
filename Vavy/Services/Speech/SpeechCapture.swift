import Foundation

/// A bounded, in-memory mono recording. No learner audio is written to the lesson library.
nonisolated struct SpeechCapture {
    let rate: Double
    private(set) var track: [PitchSample] = []
    private var pcm = [Int16]()
    private var clipped = 0
    private var tooLong = false

    init(rate: Double) { self.rate = rate }

    mutating func append(_ samples: UnsafeBufferPointer<Float>, pitch: [PitchSample]) {
        guard !tooLong else { return }
        guard pcm.count + samples.count <= Int(rate * 45) else { tooLong = true; return }
        for x in samples {
            let value = x.isFinite ? x : 0
            if abs(value) >= 0.995 { clipped += 1 }
            pcm.append(Int16(max(-1, min(1, value)) * 32767))
        }
        track.append(contentsOf: pitch)
    }

    var issue: String? {
        if tooLong { return "Try a shorter take, under 45 seconds." }
        if clipped > pcm.count / 100 { return "The recording distorted. Move the phone a little farther away." }
        if track.compactMap(\.hz).count < 4 { return "I couldn’t hear enough clear speech. Move closer and try again." }
        return nil
    }

    var wav: Data? {
        guard !pcm.isEmpty, !tooLong else { return nil }
        var data = Data("RIFF".utf8)
        func write<T: FixedWidthInteger>(_ x: T) {
            var value = x.littleEndian
            withUnsafeBytes(of: &value) { data.append(contentsOf: $0) }
        }
        write(UInt32(36 + pcm.count * 2))
        data.append(contentsOf: "WAVEfmt ".utf8)
        write(UInt32(16))
        write(UInt16(1))
        write(UInt16(1))
        write(UInt32(rate))
        write(UInt32(rate) * 2)
        write(UInt16(2))
        write(UInt16(16))
        data.append(contentsOf: "data".utf8)
        write(UInt32(pcm.count * 2))
        pcm.withUnsafeBytes { data.append(contentsOf: $0) }
        return data
    }
}
