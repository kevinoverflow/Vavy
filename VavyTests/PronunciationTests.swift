import AVFoundation
import Foundation
import SwiftData
import Testing
@testable import Vavy

@MainActor
struct PronunciationTests {
    private func track(_ semitones: Double, hz: Double = 145, length: Int = 40) -> [PitchSample] {
        (0..<length).map { i in
            let offset = semitones * Double(i) / Double(length - 1)
            return PitchSample(time: 0.01 * Double(i), hz: hz * pow(2, offset / 12))
        }
    }

    private func transcript(_ word: String, confidence: Float = 0.9) -> HeardTranscript {
        HeardTranscript(text: word, words: [.init(text: word, start: 0, duration: 0.4, confidence: confidence)])
    }

    @Test func southernMergerPreservesSpellingAndBaseVowels() {
        let north = PronunciationScorer.score(expected: "mã", heard: transcript("mả"), pitch: [])
        #expect(!north.passed)
        let south = PronunciationScorer.score(expected: "mã", heard: transcript("mả"), pitch: [], dialect: .south)
        #expect(south.passed)
        #expect(south.verdicts.first?.expected == "mã")
        #expect(!PronunciationScorer.score(expected: "mã", heard: transcript("mở"), pitch: [], dialect: .south).passed)
        #expect(Tone.nga.guide(in: .south) == Tone.hoi.guide(in: .south))
    }

    @Test func speechIssuesDoNotBecomeMistakes() {
        let store = ProgressStore(context: ContentTests.memoryContext())
        for result in [
            PronunciationScorer.score(expected: "má", heard: transcript("mà", confidence: 0.05), pitch: []),
            PronunciationScorer.score(expected: "má", heard: transcript("má"), pitch: [], issue: "Clipped"),
            PronunciationScorer.score(expected: "má", heard: nil, pitch: [])
        ] {
            #expect(result.uncertainty != nil)
            #expect(!result.passed)
            store.recordSpeech(result)
        }
        #expect(store.recentSlips().isEmpty)
        #expect(store.weeklyTones(.north).isEmpty)
    }

    @Test func weeklyStatsSeparateDialectsAndExcludeOldAndWrongWords() {
        let store = ProgressStore(context: ContentTests.memoryContext())
        for word in ["má", "mà", "tá"] {
            store.recordSpeech(PronunciationScorer.score(expected: "má", heard: transcript(word), pitch: []))
        }
        #expect(store.weeklyTones(.north)[.sac]?.total == 2)
        #expect(store.weeklyTones(.north)[.sac]?.matches == 1)
        #expect(store.weeklyTones(.south).isEmpty)
        #expect(store.weeklyTones(.north, now: Date.now.addingTimeInterval(8 * 86400)).isEmpty)
        #expect(store.recentSlips().count == 1)
        store.resetAll()
        #expect(store.weeklyTones(.north).isEmpty)
    }

    @Test func targetedDrillPracticesRealConfusions() {
        let words = ["ma", "mã", "mả", "mà"].map { ToneExplorerActivity.ToneWord(word: $0, meaning: "") }
        let slip = ToneSlip(word: "mã", expected: .nga, heard: .hoi)
        let north = SpeakingTrainer.practiceOrder(words: words, counts: [:], slips: [slip], dialect: .north)
        #expect(Set(north) == [1, 2])
        let south = SpeakingTrainer.practiceOrder(words: words, counts: [.nga: .init(matches: 0, total: 3)],
                                                   slips: [slip], dialect: .south)
        #expect(south.first == 1)
        #expect(!south.contains(2))
    }

    @Test func acousticFeedbackDoesNotGateProgress() throws {
        let flat = PronunciationScorer.score(expected: "má", heard: transcript("má"), pitch: track(0), predict: { _, _, _ in 0 })
        let rising = PronunciationScorer.score(expected: "má", heard: transcript("má"), pitch: track(6))
        let a = try #require(flat.focus?.advice)
        let b = try #require(rising.focus?.advice)
        #expect(a.shape < b.shape)
        #expect(a.tip != nil)
        #expect(a.modelFit == 0)
        #expect(flat.passed)
        #expect(b.tip == nil)
        let long = PronunciationScorer.score(expected: "mạ", heard: transcript("mạ"), pitch: track(-4, length: 75))
        #expect((long.focus?.advice?.timing ?? 100) < 100)
    }

    @Test func estimatedWordBoundariesSkipPitchCoaching() {
        let score = PronunciationScorer.score(expected: "bà má", heard: transcript("bà má"), pitch: track(5))
        #expect(score.passed)
        #expect(score.verdicts.allSatisfy { $0.advice == nil })
    }

    @Test func calibrationRejectsMonotoneAndNormalizesSpeakerRange() throws {
        #expect(VoiceProfile(track(0)) == nil)
        let profile = try #require(VoiceProfile(track(12, length: 100)))
        let raw = try #require(ToneSample(track: track(6)))
        let normalized = try #require(ToneSample(track: track(6), profile: profile))
        #expect(normalized.contour.compactMap { $0 }.max()! < raw.contour.compactMap { $0 }.max()!)
        let defaults = try #require(UserDefaults(suiteName: UUID().uuidString))
        AppSettings(defaults: defaults).voiceProfile = profile
        #expect(AppSettings(defaults: defaults).voiceProfile == profile)
        AppSettings(defaults: defaults).voiceProfile = nil
        #expect(AppSettings(defaults: defaults).voiceProfile == nil)
    }

    @Test func replayIsDecodableAndBadTakesAreFlagged() throws {
        var clip = SpeechCapture(rate: 16000)
        let samples = (0..<6400).map { Float(sin(Double($0) * 0.05) * 0.3) }
        samples.withUnsafeBufferPointer { clip.append($0, pitch: track(0)) }
        #expect(clip.issue == nil)
        let data = try #require(clip.wav)
        let player = try AVAudioPlayer(data: data)
        #expect(abs(player.duration - 0.4) < 0.001)
        var clipped = SpeechCapture(rate: 16000)
        [Float](repeating: 1, count: 100).withUnsafeBufferPointer { clipped.append($0, pitch: track(0)) }
        #expect(clipped.issue != nil)
        #expect(SpeechCapture(rate: 16000).issue != nil)
    }

    @Test func pausesAndWrittenContrastsOfferFocusedHints() {
        let line = HeardTranscript(text: "xin chào", words: [
            .init(text: "xin", start: 0, duration: 0.3),
            .init(text: "chào", start: 1.5, duration: 0.3)
        ])
        let result = PronunciationScorer.score(expected: "Xin chào", heard: line, pitch: [])
        #expect(result.rhythmTip?.contains("xin") == true)
        #expect(result.passed)
        #expect(PronunciationFeedback.spellingHint(expected: "ba", heard: "ma").contains("opening"))
        #expect(PronunciationFeedback.spellingHint(expected: "đâu", heard: "đau").contains("vowels"))
        #expect(PronunciationFeedback.spellingHint(expected: "bát", heard: "bác").contains("ending"))
    }

    @Test func unusablePitchStillAllowsRecognition() {
        let sparse = [PitchSample(time: 0, hz: 135), PitchSample(time: 0.1, hz: nil)]
        let result = PronunciationScorer.score(expected: "mã", heard: transcript("mã"), pitch: sparse)
        #expect(result.passed)
        #expect(result.focus?.advice == nil)
        #expect(result.focus?.contour == nil)
    }

    @Test func narrowBandInputKeepsPitchAndTimeBase() throws {
        let input = (0..<8000).map { Float(sin(2 * Double.pi * 160 * Double($0) / 8000) * 0.2) }
        let detector = PitchDetector()
        let frames = input.withUnsafeBufferPointer { detector.process($0, inputRate: 8000) }
        let last = try #require(frames.last)
        #expect(abs(last.time - 0.98) < 0.01)
        let pitch = try #require(PitchMath.median(frames.compactMap(\.hz)))
        #expect(abs(pitch - 160) < 4)
    }

    @Test func realRecordedTonesHaveOppositeSlopes() throws {
        let high = try #require(SpeechReference.find("má", .south)?.url)
        let low = try #require(SpeechReference.find("mà", .south)?.url)
        let rise = try #require(try ToneSample.read(high))
        let fall = try #require(try ToneSample.read(low))
        #expect((rise.contour.last! ?? 0) > 2)
        #expect((fall.contour.last! ?? 0) < -1)
    }

    @Test func bundledModelRunsOnDeviceAndReferencesPlay() throws {
        #expect(SpeechReference.find("MÁ", .south) != nil)
        #expect(SpeechReference.find("mã", .north) != nil)
        for ref in SpeechReference.all {
            let url = try #require(ref.url)
            let player = try AVAudioPlayer(contentsOf: url)
            #expect(player.duration > 0.1)
        }
        let sample = try #require(ToneSample(track: track(6)))
        let fit = try #require(ToneModel.fit(sample, .sac, .north))
        let opposite = try #require(ToneModel.fit(sample, .huyen, .north))
        #expect(fit > opposite)
    }
}
