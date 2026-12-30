import SwiftUI

struct CalibrationPanel: View {
    @Environment(AppSettings.self) private var settings
    @Environment(Speaker.self) private var speaker
    @Environment(PronunciationRecorder.self) private var recorder
    @State private var message: String?

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                Image(systemName: "waveform").font(.system(size: 42)).foregroundStyle(Palette.greenText)
                Text("Find your comfortable range").font(.vavy(22, .heavy))
                Text("Say these three syllables twice, slowly. Stay level, go down, then rise. Use your normal speaking voice.")
                Text("ma   mà   má").font(.vavy(36, .heavy)).foregroundStyle(Palette.greenText)
                if recorder.isListening || recorder.phase == .processing {
                    ListeningPanel(text: nil, partial: "", trace: recorder.liveTrace) {
                        Task { await finish() }
                    }
                } else if recorder.phase == .preparing {
                    ProgressView()
                } else {
                    RecordButton(isRecording: false) {
                        Task {
                            speaker.stop()
                            message = nil
                            await recorder.start(calibrationOnly: true)
                        }
                    }
                    if case .failed(let reason) = recorder.phase { Text(reason).foregroundStyle(Palette.clayText) }
                    if let message { Text(message).font(.vavy(15, .bold)) }
                    if let profile = settings.voiceProfile {
                        Text("Midpoint \(Int(profile.medianHz)) Hz · Range \(profile.range, specifier: "%.1f") semitones")
                        Button("Clear calibration", role: .destructive) { settings.voiceProfile = nil; message = nil }
                    }
                }
                Text("Calibration is optional. Only your pitch midpoint and range are saved on this device. You can recalibrate any time.")
                    .font(.vavy(13)).foregroundStyle(Palette.muted)
            }
            .font(.vavy(16)).multilineTextAlignment(.center).padding(20).card(radius: 22).padding()
        }
        .navigationTitle("Voice calibration").navigationBarTitleDisplayMode(.inline)
        .pageBackground()
        .onDisappear { recorder.cancel() }
    }

    private func finish() async {
        guard recorder.isListening else { return }
        await recorder.stop()
        guard recorder.phase == .finished else { return }
        if let profile = recorder.calibration {
            settings.voiceProfile = profile
            message = "Calibration saved"
        } else {
            message = "Try again. Speak slowly and vary your pitch over all six syllables."
        }
        recorder.reset()
    }
}
