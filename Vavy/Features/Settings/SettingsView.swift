import AVFoundation
import SwiftUI

struct SettingsView: View {
    @Environment(AppSettings.self) private var settings
    @Environment(ProgressStore.self) private var progress
    @Environment(LLMService.self) private var llm
    @Environment(ContentStore.self) private var content
    @Environment(Speaker.self) private var speaker
    @Environment(\.dismiss) private var dismiss
    @Environment(AppRouter.self) private var router
    @Environment(FeedbackCenter.self) private var feedback
    @State private var confirmReset = false

    var body: some View {
        @Bindable var settings = settings
        Form {
            Section("Học tập · Learning") {
                Picker("Daily goal", selection: $settings.dailyGoal) {
                    ForEach([10, 20, 30, 50], id: \.self) { Text("\($0) XP").tag($0) }
                }
                Picker("Dialect", selection: $settings.dialect) {
                    ForEach(Dialect.allCases) { Text($0.label).tag($0) }
                }
                Toggle("Show English translations", isOn: $settings.showEnglish)
            }

            Section {
                VStack(alignment: .leading) {
                    Text("Speaking speed: \(Int(settings.speechRate * 100))%")
                    Slider(value: $settings.speechRate, in: 0.5...1.2, step: 0.05) { Text("Speaking speed") }
                }
                Picker("Voice", selection: $settings.voiceIdentifier) {
                    Text("VieNeu · Match dialect").tag(String?.none)
                    ForEach(VieNeuVoice.allCases) { voice in
                        Text(voice.label).tag(Optional(voice.id))
                    }
                    Text("Apple · Automatic").tag(Optional(Speaker.automaticAppleID))
                    ForEach(Speaker.vietnameseVoices, id: \.identifier) { voice in
                        Text("\(voice.name)\(voice.quality == .enhanced ? " (Enhanced)" : voice.quality == .premium ? " (Premium)" : "")")
                            .tag(Optional(voice.identifier))
                    }
                }
                Button("Thử giọng · Test voice") { speaker.testVoice() }
                if let result = speaker.voiceTest {
                    Text(result).font(.footnote).foregroundStyle(.secondary)
                }
                NavigationLink("Voice calibration") { CalibrationPanel() }
                Toggle("Prefer on-device recognition", isOn: $settings.preferOnDeviceRecognition)
            } header: {
                Text("Giọng nói · Speech")
            } footer: {
                Text("VieNeu reads lessons and AI replies on this device. Recorded examples play first. If synthesis fails, Vavy uses the Apple voice. For offline conversations, choose Apple Intelligence in AI settings and install Vietnamese dictation for voice input.")
            }
            .onChange(of: settings.voiceIdentifier) { speaker.stop() }
            .onChange(of: settings.dialect) { speaker.stop() }

            Section("Trí tuệ nhân tạo · AI") {
                NavigationLink {
                    AISettingsView()
                } label: {
                    LabeledContent("Provider") {
                        VStack(alignment: .trailing, spacing: 2) {
                            Text(settings.llmProvider.label)
                            if let message = llm.availability.message, settings.llmProvider != .off {
                                Text(message).font(.caption).foregroundStyle(Palette.clayText).lineLimit(2)
                            }
                        }
                    }
                }
            }

            Section {
                NavigationLink {
                    LessonLibraryView()
                } label: {
                    LabeledContent("Lesson packs", value: "\(content.entries.count)")
                }
            } header: {
                Text("Bài học · Lessons")
            } footer: {
                Text("Lessons are JSON files. Import them from Files or a URL, or generate new ones with AI.")
            }

            Section {
                Toggle("Shake to give feedback", isOn: $settings.shakeForFeedback)
                Button("Gửi phản hồi ngay · Send feedback now") {
                    // Close Settings first so the screenshot shows the app, not this sheet.
                    router.showSettings = false
                    Task {
                        try? await Task.sleep(for: .milliseconds(700))
                        feedback.begin()
                    }
                }
                NavigationLink {
                    FeedbackListView()
                } label: {
                    LabeledContent("Saved feedback", value: "\(feedback.items.count)")
                }
            } header: {
                Text("Phản hồi · Feedback")
            } footer: {
                Text("Shake on any screen to capture it, draw on it and add a note. Feedback is saved in Files › On My iPhone › Vavy › Feedback and can be shared from there.")
            }

            Section("Tiến độ · Progress") {
                LabeledContent("Total XP", value: "\(progress.totalXP)")
                LabeledContent("Streak", value: progress.streak == 1 ? "1 day" : "\(progress.streak) days")
                Button("Reset all progress", role: .destructive) { confirmReset = true }
            }

            Section("Về ứng dụng · About") {
                LabeledContent("Version", value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0")
                Text("Typeface: Be Vietnam Pro, © The Be Vietnam Pro Project Authors, SIL Open Font License 1.1.")
                    .font(.footnote).foregroundStyle(Palette.muted)
            }
        }
        .navigationTitle("Cài đặt")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Xong") { dismiss() } } }
        .confirmationDialog("Reset all progress?", isPresented: $confirmReset, titleVisibility: .visible) {
            Button("Reset progress", role: .destructive) { progress.resetAll() }
        } message: {
            Text("XP, streak, completed activities and flashcard schedules are deleted. Imported lessons stay.")
        }
        .task { await llm.refresh() }
    }
}
