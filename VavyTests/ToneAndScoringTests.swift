import Foundation
import Testing
@testable import Vavy

struct ToneTests {
    @Test(arguments: [
        ("ma", Tone.ngang), ("mà", .huyen), ("má", .sac), ("mả", .hoi), ("mã", .nga), ("mạ", .nang),
        ("người", .huyen), ("được", .nang), ("tiếng", .sac), ("phở", .hoi), ("muỗng", .nga), ("đâu", .ngang),
        ("Mẹ", .nang), ("Ỗ", .nga),
    ])
    func detectsTone(word: String, tone: Tone) {
        #expect(Tone.of(word) == tone)
    }

    @Test func detectsToneInDecomposedText() {
        // "bát" typed as a + combining acute.
        #expect(Tone.of("ba\u{0301}t") == .sac)
    }

    @Test func stripToneKeepsVowelQualityMarks() {
        #expect(Tone.stripTone("đầu") == "đâu")
        #expect(Tone.stripTone("người") == "ngươi")
        #expect(Tone.stripTone("bạt") == "bat")
        #expect(Tone.stripTone("Ỗ") == "Ô")
    }

    @Test func splitsSyllablesAndDropsPunctuation() {
        #expect(Syllables.split("Ngon quá! Cảm ơn chị.") == ["Ngon", "quá", "Cảm", "ơn", "chị"])
        #expect(Syllables.split("  “Xin chào,”  ") == ["Xin", "chào"])
    }

    @Test func everyToneHasFivePointContour() {
        for tone in Tone.allCases { #expect(tone.referenceContour.count == 5) }
    }
}

struct ScorerTests {
    private func heard(_ text: String) -> HeardTranscript {
        let words = Syllables.split(text).enumerated().map { i, w in HeardWord(text: w, start: Double(i) * 0.3, duration: 0.3) }
        return HeardTranscript(text: text, words: words)
    }

    @Test func exactLinePasses() {
        let result = PronunciationScorer.score(expected: "Cho em một bát phở bò.", heard: heard("cho em một bát phở bò"), pitch: [])
        #expect(result.passed)
        #expect(result.correctCount == 6)
    }

    @Test func wrongToneIsReportedOnTheRightSyllable() {
        let result = PronunciationScorer.score(expected: "Cho em một bát phở bò.", heard: heard("cho em một bạt phở bò"), pitch: [])
        #expect(!result.passed)
        let miss = try! #require(result.firstMiss)
        #expect(miss.expected == "bát")
        #expect(miss.status == .wrongTone(heard: "bạt", heardTone: .nang))
    }

    @Test func missingSyllableIsMarkedMissing() {
        let result = PronunciationScorer.score(expected: "Ít hành thôi ạ.", heard: heard("ít hành thôi"), pitch: [])
        #expect(result.verdicts.map(\.isCorrect) == [true, true, true, false])
        #expect(result.verdicts.last?.status == .missing)
    }

    @Test func extraHeardWordsDoNotShiftAlignment() {
        let result = PronunciationScorer.score(expected: "Ngon quá!", heard: heard("ừ ngon quá"), pitch: [])
        #expect(result.passed)
    }

    @Test func nothingHeardFails() {
        let result = PronunciationScorer.score(expected: "Xin chào", heard: nil, pitch: [])
        #expect(!result.passed)
        #expect(result.verdicts.allSatisfy { $0.status == .missing })
    }

    @Test func multiSyllableSegmentsAreSplitWithTimings() {
        let transcript = HeardTranscript(text: "cảm ơn", words: [HeardWord(text: "cảm ơn", start: 1, duration: 0.6)])
        let timed = PronunciationScorer.timedSyllables(transcript, pitch: [])
        #expect(timed.map(\.text) == ["cảm", "ơn"])
        #expect(abs(timed[1].start - 1.3) < 0.0001)
    }

    @Test func contourFollowsARisingPitch() {
        // 120 → 160 Hz over one second: a rising (sắc-like) contour.
        let pitch = (0..<50).map { i in PitchSample(time: Double(i) * 0.02, hz: 120 + Double(i) * 0.8) }
        let contour = PitchMath.contour(pitch, from: 0, to: 1, reference: 140)
        let values = contour.compactMap { $0 }
        #expect(values.count == 5)
        #expect(values.first == 0)
        #expect(values.last! > 3)
    }
}

struct PitchDetectorTests {
    @Test func detectsASineAt200Hz() {
        let rate = 48_000.0
        let samples = (0..<9600).map { Float(0.3 * sin(2 * .pi * 200 * Double($0) / rate)) }
        let detector = PitchDetector()
        let out = samples.withUnsafeBufferPointer { detector.process($0, inputRate: rate) }
        let voiced = out.compactMap(\.hz)
        #expect(!voiced.isEmpty)
        let median = try! #require(PitchMath.median(voiced))
        #expect(abs(median - 200) < 4)
    }

    @Test func silenceIsUnvoiced() {
        let detector = PitchDetector()
        let silence = [Float](repeating: 0, count: 9600)
        let out = silence.withUnsafeBufferPointer { detector.process($0, inputRate: 48_000) }
        #expect(!out.isEmpty)
        #expect(out.allSatisfy { $0.hz == nil })
    }
}
