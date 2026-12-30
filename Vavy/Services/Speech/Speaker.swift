import AVFoundation
import Observation

/// Coordinates recordings, VieNeu lesson audio, on-device synthesis and Apple speech.
@Observable
final class Speaker: NSObject, AVSpeechSynthesizerDelegate, AVAudioPlayerDelegate {
    @ObservationIgnored nonisolated(unsafe) private let synthesizer = AVSpeechSynthesizer()
    @ObservationIgnored private var player: AVAudioPlayer?
    private var activeID: ObjectIdentifier?
    private var following: Data?
    private let settings: AppSettings
    private(set) var isSpeaking = false
    /// The text currently being spoken, so buttons can show a playing state.
    private(set) var current: String?

    static let automaticAppleID = "apple:automatic"
    private let client: VieNeuSynthesizer
    @ObservationIgnored private var pending: Task<Void, Never>?
    @ObservationIgnored private var waitingForPlayback: CheckedContinuation<Void, Never>?
    private(set) var voiceTest: String?

    init(settings: AppSettings, client: VieNeuSynthesizer = .shared) {
        self.client = client
        self.settings = settings
        super.init()
        synthesizer.delegate = self
    }

    static var vietnameseVoices: [AVSpeechSynthesisVoice] {
        AVSpeechSynthesisVoice.speechVoices()
            .filter { $0.language.hasPrefix("vi") }
            .sorted { ($0.quality.rawValue, $0.name) > ($1.quality.rawValue, $1.name) }
    }

    func replay(_ data: Data) {
        stop()
        play(data)
    }

    @discardableResult
    private func play(_ data: Data, speed: Double = 1) -> Bool {
        guard let clip = try? AVAudioPlayer(data: data), clip.duration > 0 else { return false }
        AudioSessionCoordinator.activateForPlayback()
        clip.delegate = self
        if speed != 1 {
            clip.enableRate = true
            clip.rate = Float(speed)
        }
        guard clip.play() else { return false }
        player = clip
        activeID = ObjectIdentifier(clip)
        isSpeaking = true
        return true
    }

    func reference(_ text: String, dialect: Dialect, followedBy recording: Data? = nil) {
        stop()
        following = recording
        if let url = SpeechReference.find(text, dialect)?.url,
           let data = try? Data(contentsOf: url), play(data) {
            current = text
        } else {
            synthesize(text, dialect: dialect, rate: nil)
        }
    }

    func synthesizedLabel(_ text: String, dialect: Dialect) -> String {
        if let voice = VieNeuVoice.selected(settings.voiceIdentifier, dialect: dialect) {
            return voice.label
        }
        return "Apple voice · Accent may vary"
    }

    func speak(_ text: String, dialect: Dialect? = nil, rate: Double? = nil) {
        stop()
        synthesize(text, dialect: dialect ?? settings.dialect, rate: rate)
    }

    private func synthesize(_ text: String, dialect: Dialect, rate: Double?) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { following = nil; return }
        let speed = rate ?? settings.speechRate
        current = trimmed
        isSpeaking = true
        if let voice = VieNeuVoice.selected(settings.voiceIdentifier, dialect: dialect) {
            if let clip = VieNeuPack.bundled?.clip(trimmed, voice: voice), play(clip, speed: speed) { return }
            requestSpeech(trimmed, voice: voice, speed: speed)
            return
        }
        speakWithApple(trimmed, speed: speed)
    }

    /// Exercise the model directly, bypassing both prerecorded clips and the replay cache.
    func testVoice() {
        let text = "Hôm nay chúng ta cùng luyện nói tiếng Việt."
        guard let voice = VieNeuVoice.selected(settings.voiceIdentifier, dialect: settings.dialect) else {
            speak(text)
            return
        }
        stop()
        current = text
        isSpeaking = true
        voiceTest = "Generating on this device…"
        requestSpeech(text, voice: voice, speed: settings.speechRate, testing: true)
    }

    private func requestSpeech(_ text: String, voice: VieNeuVoice, speed: Double, testing: Bool = false) {
        pending = Task { [weak self, client] in
            // Render at most one sentence ahead. A slow render can finish after
            // the player, and a cached render can finish before the player.
            let sentences = VieNeuTokenizer.sentences(text)
            for (index, sentence) in sentences.enumerated() {
                let audio = try? await client.synthesize(sentence, voice: voice, useCache: !testing)
                guard !Task.isCancelled, let self else { return }
                if self.player != nil {
                    await withCheckedContinuation { self.waitingForPlayback = $0 }
                }
                guard !Task.isCancelled else { return }
                if index + 1 == sentences.count { self.pending = nil }
                if let audio, self.play(audio, speed: speed) {
                    if testing { self.voiceTest = "Generated on device · \(voice.rawValue)" }
                } else if testing {
                    self.stop()
                    self.voiceTest = "Couldn’t play the on-device VieNeu voice."
                    return
                } else {
                    self.pending = nil
                    self.speakWithApple(sentences[index...].joined(separator: " "), speed: speed)
                    return
                }
            }
        }
    }

    private func speakWithApple(_ text: String, speed: Double) {
        AudioSessionCoordinator.activateForPlayback()
        let utterance = AVSpeechUtterance(string: text)
        let voices = Self.vietnameseVoices
        utterance.voice = voices.first { $0.identifier == settings.voiceIdentifier }
            ?? voices.first ?? AVSpeechSynthesisVoice(language: "vi-VN")
        utterance.rate = Float(Double(AVSpeechUtteranceDefaultSpeechRate) * speed)
        activeID = ObjectIdentifier(utterance)
        synthesizer.speak(utterance)
    }

    func stop() {
        pending?.cancel()
        pending = nil
        waitingForPlayback?.resume()
        waitingForPlayback = nil
        voiceTest = nil
        activeID = nil
        following = nil
        player?.stop()
        player = nil
        synthesizer.stopSpeaking(at: .immediate)
        isSpeaking = false
        current = nil
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        let id = ObjectIdentifier(utterance)
        Task { @MainActor in self.finish(id) }
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        let id = ObjectIdentifier(player)
        Task { @MainActor in self.finish(id) }
    }

    private func finish(_ id: ObjectIdentifier) {
        guard activeID == id else { return }
        player = nil
        activeID = nil
        if pending != nil {
            waitingForPlayback?.resume()
            waitingForPlayback = nil
            return
        }
        current = nil
        isSpeaking = false
        if let data = following {
            following = nil
            play(data)
        }
    }
}

/// Keeps the shared audio session in the right mode for speaking vs. listening.
enum AudioSessionCoordinator {
    static func activateForPlayback() {
        let session = AVAudioSession.sharedInstance()
        guard session.category != .playAndRecord || !session.isOtherAudioPlaying else { return }
        try? session.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker, .allowBluetoothHFP, .duckOthers])
        try? session.setActive(true)
    }

    static func activateForRecording() throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playAndRecord, mode: .measurement, options: [.defaultToSpeaker, .allowBluetoothHFP, .duckOthers])
        try session.setActive(true, options: .notifyOthersOnDeactivation)
    }

    static func restoreAfterRecording() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker, .allowBluetoothHFP, .duckOthers])
    }
}
