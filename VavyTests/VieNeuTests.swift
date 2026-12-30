import AVFoundation
import Foundation
import Testing
@testable import Vavy

@MainActor
struct VieNeuTests {
    @Test func dialectDefaultsAndExistingPreferences() throws {
        let suite = "VieNeuTests-\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = AppSettings(defaults: defaults)
        #expect(VieNeuVoice.selected(settings.voiceIdentifier, dialect: .north) == .doanTrang)
        #expect(VieNeuVoice.selected(settings.voiceIdentifier, dialect: .south) == .myDuyen)
        settings.voiceIdentifier = VieNeuVoice.myDuyen.id
        #expect(VieNeuVoice.selected(AppSettings(defaults: defaults).voiceIdentifier, dialect: .north) == .myDuyen)
        #expect(VieNeuVoice.selected("com.apple.voice.compact.vi-VN.Linh", dialect: .north) == nil)
        #expect(VieNeuVoice.selected(Speaker.automaticAppleID, dialect: .south) == nil)
    }

    @Test func toneMarksAndPunctuationSurviveLookup() throws {
        let pack = try #require(VieNeuPack.bundled)
        #expect(Set(["ma", "mà", "má", "mả", "mã", "mạ"].map(VieNeuPack.key)).count == 6)
        #expect(VieNeuPack.key("Bạn khỏe không?") != VieNeuPack.key("Bạn khỏe không."))
        let text = "  XIN \n chào! ".decomposedStringWithCanonicalMapping
        let north = try #require(pack.clip(text, voice: .doanTrang))
        let south = try #require(pack.clip("Xin chào!", voice: .myDuyen))
        #expect(north != south)
        #expect(pack.clip("Không nằm trong bài học này.", voice: .myDuyen) == nil)
        for data in [north, south] {
            let audio = try AVAudioPlayer(data: data)
            #expect(audio.duration > 0.1)
            #expect(audio.numberOfChannels == 1)
        }
    }

    @Test func bundledLessonAudioCoverage() throws {
        let pack = try #require(VieNeuPack.bundled)
        let content = ContentStore(bundle: .main, importDirectory: URL.temporaryDirectory.appending(path: UUID().uuidString))
        var prompts = Set(["Xin chào! Chúc bạn học tốt."])
        for letter in VietnameseAlphabet.letters + VietnameseAlphabet.combinations {
            prompts.insert(letter.name)
            prompts.insert(letter.example)
        }
        for activity in content.packs.flatMap(\.activities) {
            switch activity {
            case .toneExplorer(let lesson):
                prompts.formUnion(lesson.words.map(\.word))
            case .quiz(let lesson):
                prompts.formUnion(lesson.questions.compactMap(\.audio))
            case .phrasebook(let lesson):
                prompts.formUnion(lesson.phrases.map(\.vi))
                prompts.formUnion(lesson.phrases.compactMap(\.south))
            case .vocab(let lesson):
                prompts.formUnion(lesson.cards.map(\.vi))
                prompts.formUnion(lesson.cards.compactMap(\.example))
            case .conversation(let lesson):
                for turn in lesson.turns {
                    prompts.insert(turn.user.vi)
                    prompts.insert(turn.partner.vi)
                }
                if let line = lesson.roleplay?.opening { prompts.insert(line) }
            case .spotError(let lesson):
                prompts.formUnion(lesson.items.map(\.fixed))
            case .buildSentence(let lesson):
                prompts.formUnion(lesson.items.map(\.vi))
            }
        }
        for voice in VieNeuVoice.allCases {
            let missing = prompts.filter { !pack.contains($0, voice: voice) }
            #expect(missing.isEmpty, "\(voice.rawValue) missing \(missing.count) prompts, including \(missing.prefix(5))")
        }
    }

    @Test func mobileTokenizerMatchesSpeechTest() throws {
        let tokenizer = try VieNeuTokenizer()
        let input = "Xin chào, tôi đang học tiếng Việt với Vavy."
        let prompts = try tokenizer.prompts(input.decomposedStringWithCanonicalMapping)
        #expect(prompts.count == 1)
        // From Speech Test's SEA-G2P and Turbo tokenizer, including punctuation and spaces.
        #expect(prompts.first?.ids == [
            159, 325, 149, 154, 358, 319, 325, 141, 327, 94, 163, 88, 358, 330, 325, 155, 150,
            76, 307, 326, 141, 327, 303, 347, 325, 306, 98, 151, 358, 330, 325, 149, 310, 311,
            303, 360, 325, 149, 310, 98, 160, 330, 360, 326, 308, 327, 311, 150, 360, 325,
            141, 327, 360, 325, 149, 90
        ])
        let tones = try ["ma", "mà", "má", "mả", "mã", "mạ"].map { try tokenizer.prompts($0).first?.ids }
        #expect(Set(tones).count == 6)
        #expect(try tokenizer.prompts("25").first?.ids == tokenizer.prompts("hai mươi lăm").first?.ids)
        #expect(try tokenizer.prompts(String(repeating: "Xin chào ", count: 100)).allSatisfy { $0.ids.count <= 180 })
        #expect(throws: VieNeuTokenizer.Failure.self) { try tokenizer.prompts("…") }
    }

    @Test func onDeviceSynthesisOfNewLines() async throws {
        let client = VieNeuSynthesizer.shared
        let text = "Chiều mai bạn có muốn đi uống cà phê với mình không?"
        let pack = try #require(VieNeuPack.bundled)
        var readings = Set<Data>()
        for voice in VieNeuVoice.allCases {
            #expect(!pack.contains(text, voice: voice))
            let audio = try await client.synthesize(text, voice: voice)
            let player = try AVAudioPlayer(data: audio)
            #expect(player.duration > 1 && player.duration < 8)
            #expect(player.format.sampleRate == 48_000)
            #expect(player.numberOfChannels == 1)
            #expect(try await client.synthesize(text, voice: voice) == audio)
            readings.insert(audio)
        }
        #expect(readings.count == 2)

        // Exercise the warm path with different text and more than one sentence.
        let other = try await client.synthesize("Tuyệt quá! Chúng mình cùng đi nào.", voice: .myDuyen)
        #expect(!readings.contains(other))
        #expect(try AVAudioPlayer(data: other).duration > 1)
    }

    @Test func splitsRepliesWithoutDroppingWords() {
        let reply = "Xin chào! Bạn muốn ăn gì? Tôi có cơm và phở."
        #expect(VieNeuTokenizer.sentences(reply) == ["Xin chào!", "Bạn muốn ăn gì?", "Tôi có cơm và phở."])
        let long = String(repeating: "Tiếng Việt ", count: 100).trimmingCharacters(in: .whitespaces)
        let sentences = VieNeuTokenizer.sentences(long)
        #expect(sentences.count > 1)
        #expect(sentences.joined(separator: " ") == long)
    }

    @Test func interruptedRenderDoesNotReturnAudio() async throws {
        let task = Task {
            try await VieNeuSynthesizer.shared.synthesize(
                String(repeating: "Trên đường đi làm hôm nay tôi gặp bạn. ", count: 8),
                voice: .doanTrang, useCache: false
            )
        }
        try await Task.sleep(for: .milliseconds(50))
        task.cancel()
        do {
            _ = try await task.value
            Issue.record("Cancelled synthesis returned audio")
        } catch is CancellationError {
            // Expected even if cancellation occurred during an ONNX step.
        }
    }

    @Test func stoppingPendingSpeechAlsoCancelsFallback() async throws {
        let suite = "VieNeuTests-\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let speaker = Speaker(settings: AppSettings(defaults: defaults))
        speaker.speak("Một câu mới ngoài bài học.")
        #expect(speaker.isSpeaking)
        speaker.stop()
        try await Task.sleep(for: .milliseconds(100))
        #expect(!speaker.isSpeaking)
        #expect(speaker.current == nil)
    }
}
