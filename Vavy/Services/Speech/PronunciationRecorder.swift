import AVFoundation
import Observation
import Speech

/// One recognized word with its timing in the recording.
struct HeardWord: Sendable, Hashable {
    var text: String
    var start: Double
    var duration: Double
    var confidence: Float? = nil
    var estimatedTime = false
}

struct HeardTranscript: Sendable, Hashable {
    var text: String
    var words: [HeardWord]

    nonisolated init(text: String, words: [HeardWord]) {
        self.text = text
        self.words = words
    }

    nonisolated init(_ transcription: SFTranscription) {
        text = transcription.formattedString
        words = transcription.segments.map { HeardWord(text: $0.substring, start: $0.timestamp, duration: $0.duration, confidence: $0.confidence) }
    }
}

/// Records the microphone, streams it to Apple's Vietnamese speech recognizer and
/// tracks pitch for the live trace and per-syllable contours.
@Observable
final class PronunciationRecorder {
    enum Phase: Equatable {
        case idle, preparing, listening, processing, finished
        case failed(String)
    }

    private(set) var phase: Phase = .idle
    private(set) var partialText = ""
    private(set) var transcript: HeardTranscript?
    private(set) var pitchTrack: [PitchSample] = []
    /// Recent pitch in semitones relative to the speaker's running median, for the live trace.
    private(set) var liveTrace: [Double?] = []

    private let settings: AppSettings
    private let engine = AVAudioEngine()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var finalWaiter: CheckedContinuation<Void, Never>?
    private var gotFinal = false
    private var generation = UUID()
    private var processor: TapProcessor?
    private(set) var replay: Data?
    private var audioIssue: String?
    var busy: Bool { phase == .preparing || phase == .processing || isListening }

    func assess(_ expected: String, dialect: Dialect) -> PronunciationResult {
        let issue = audioIssue ?? (!gotFinal ? "Speech recognition didn’t finish. Please try again." : nil)
        return PronunciationScorer.score(expected: expected, heard: transcript, pitch: pitchTrack,
                                         dialect: dialect, profile: settings.voiceProfile, issue: issue,
                                         predict: ToneModel.fit)
    }

    var calibration: VoiceProfile? { audioIssue == nil ? VoiceProfile(pitchTrack) : nil }
    private let liveWindow = 120

    init(settings: AppSettings) {
        self.settings = settings
    }

    var isListening: Bool { phase == .listening }

    // MARK: Permissions

    enum PermissionState { case granted, denied(String) }

    static func requestPermissions(calibrationOnly: Bool) async -> PermissionState {
        if !calibrationOnly, await requestSpeechAuthorization() != .authorized {
            return .denied("Speech recognition is off for Vavy. Turn it on in Settings › Privacy & Security › Speech Recognition.")
        }
        guard await AVAudioApplication.requestRecordPermission() else {
            return .denied("Microphone access is off for Vavy. Turn it on in Settings › Privacy & Security › Microphone.")
        }
        return .granted
    }

    nonisolated private static func requestSpeechAuthorization() async -> SFSpeechRecognizerAuthorizationStatus {
        await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { continuation.resume(returning: $0) }
        }
    }

    // MARK: Recording

    /// Only free dictation supplies hints. Graded attempts must never prime the answer.
    func start(hints: [String] = [], calibrationOnly: Bool = false) async {
        guard !busy else { return }
        reset()
        let id = generation
        phase = .preparing

        let permission = await Self.requestPermissions(calibrationOnly: calibrationOnly)
        guard id == generation else { return }
        if case .denied(let message) = permission {
            phase = .failed(message); return
        }
        let recognizer = calibrationOnly ? nil : SFSpeechRecognizer(locale: Locale(identifier: "vi-VN"))
        if !calibrationOnly && recognizer?.isAvailable != true {
            phase = .failed("Vietnamese speech recognition is unavailable. Check your connection or dictation settings.")
            return
        }

        do {
            try AudioSessionCoordinator.activateForRecording()
        } catch {
            phase = .failed("Could not start the microphone: \(error.localizedDescription)"); return
        }

        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.addsPunctuation = false
        request.contextualStrings = hints
        request.taskHint = .dictation
        if settings.preferOnDeviceRecognition && recognizer?.supportsOnDeviceRecognition == true {
            request.requiresOnDeviceRecognition = true
        }
        self.request = calibrationOnly ? nil : request

        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else {
            AudioSessionCoordinator.restoreAfterRecording()
            phase = .failed("No microphone input is available."); return
        }
        let processor = TapProcessor(request: self.request, rate: format.sampleRate) { [weak self] samples in
            Task { @MainActor [self] in if self?.generation == id { self?.append(samples) } }
        }
        self.processor = processor
        input.removeTap(onBus: 0)
        input.installTap(onBus: 0, bufferSize: 2048, format: format, block: processor.makeBlock(sampleRate: format.sampleRate))

        engine.prepare()
        do {
            try engine.start()
        } catch {
            input.removeTap(onBus: 0)
            AudioSessionCoordinator.restoreAfterRecording()
            phase = .failed("Could not start recording: \(error.localizedDescription)"); return
        }

        gotFinal = calibrationOnly
        task = recognizer?.recognitionTask(with: request, resultHandler: RecognitionBridge.handler { [weak self] update in
            Task { @MainActor [self] in if self?.generation == id { self?.handle(update) } }
        })
        phase = .listening
    }

    /// Stops listening and waits briefly for the final transcript.
    @discardableResult
    func stop() async -> HeardTranscript? {
        guard phase == .listening else { return transcript }
        let id = generation
        phase = .processing
        stopAudio()
        if let processor {
            let capture = processor.snapshot()
            pitchTrack = capture.track
            replay = capture.wav
            audioIssue = capture.issue
        }
        processor = nil
        request?.endAudio()
        if !gotFinal {
            await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in
                finalWaiter = c
                Task { @MainActor [weak self] in
                    try? await Task.sleep(for: .seconds(3))
                    if self?.generation == id { self?.resumeWaiter() }
                }
            }
        }
        guard id == generation else { return nil }
        generation = UUID()
        task?.cancel()
        task = nil
        request = nil
        AudioSessionCoordinator.restoreAfterRecording()
        if case .failed = phase { return nil }
        phase = .finished
        return transcript
    }

    func cancel() {
        generation = UUID()
        if engine.isRunning { stopAudio() }
        task?.cancel()
        task = nil
        request = nil
        resumeWaiter()
        AudioSessionCoordinator.restoreAfterRecording()
        phase = .idle
        reset()
    }

    func reset() {
        generation = UUID()
        processor = nil
        replay = nil
        audioIssue = nil
        partialText = ""
        transcript = nil
        pitchTrack = []
        liveTrace = []
        gotFinal = false
        if case .failed = phase { phase = .idle }
        if phase == .finished { phase = .idle }
    }

    private func stopAudio() {
        if engine.isRunning { engine.stop() }
        engine.inputNode.removeTap(onBus: 0)
    }

    private func resumeWaiter() {
        finalWaiter?.resume()
        finalWaiter = nil
    }

    private func handle(_ update: RecognitionBridge.Update) {
        guard !gotFinal else { return }
        switch update {
        case .result(let heard, let isFinal):
            transcript = heard
            partialText = heard.text
            if isFinal {
                gotFinal = true
                resumeWaiter()
            }
        case .failure(let code, let message):
            // 1110 = no speech detected, 216/301 = cancelled. Treat as an empty result, not a failure.
            if [1110, 216, 301, 203].contains(code) {
                transcript = nil
                gotFinal = true
                resumeWaiter()
                return
            }
            if phase == .listening || phase == .processing {
                if engine.isRunning { stopAudio() }
                processor = nil
                task?.cancel()
                task = nil
                request = nil
                AudioSessionCoordinator.restoreAfterRecording()
                audioIssue = message
                phase = .failed(message)
            }
            resumeWaiter()
        }
    }

    private func append(_ samples: [PitchSample]) {
        guard isListening, pitchTrack.count < 4500 else { return }
        pitchTrack.append(contentsOf: samples)
        let voiced = pitchTrack.suffix(200).compactMap(\.hz)
        let reference = PitchMath.median(voiced) ?? 160
        liveTrace.append(contentsOf: samples.map { $0.hz.map { PitchMath.semitones($0, relativeTo: reference) } })
        if liveTrace.count > liveWindow { liveTrace.removeFirst(liveTrace.count - liveWindow) }
    }
}

/// Audio-thread work: feeds the recognizer and the pitch detector.
nonisolated private final class TapProcessor: @unchecked Sendable {
    private let request: SFSpeechAudioBufferRecognitionRequest?
    private let detector = PitchDetector()
    private let onPitch: @Sendable ([PitchSample]) -> Void

    private let lock = NSLock()
    private var capture: SpeechCapture
    func snapshot() -> SpeechCapture { lock.withLock { capture } }

    init(request: SFSpeechAudioBufferRecognitionRequest?, rate: Double, onPitch: @escaping @Sendable ([PitchSample]) -> Void) {
        capture = SpeechCapture(rate: rate)
        self.request = request
        self.onPitch = onPitch
    }

    func makeBlock(sampleRate: Double) -> AVAudioNodeTapBlock {
        { [self] buffer, _ in
            request?.append(buffer)
            guard let channel = buffer.floatChannelData?[0] else { return }
            let samples = UnsafeBufferPointer(start: channel, count: Int(buffer.frameLength))
            let out = detector.process(samples, inputRate: sampleRate)
            lock.withLock { capture.append(samples, pitch: out) }
            if !out.isEmpty { onPitch(out) }
        }
    }
}

/// Converts recognizer callbacks (on a background queue) into Sendable updates.
nonisolated private enum RecognitionBridge {
    enum Update: Sendable {
        case result(HeardTranscript, isFinal: Bool)
        case failure(code: Int, message: String)
    }

    static func handler(_ deliver: @escaping @Sendable (Update) -> Void) -> (SFSpeechRecognitionResult?, Error?) -> Void {
        { result, error in
            if let result {
                deliver(.result(HeardTranscript(result.bestTranscription), isFinal: result.isFinal))
            }
            if let error {
                let ns = error as NSError
                deliver(.failure(code: ns.code, message: ns.localizedDescription))
            }
        }
    }
}
