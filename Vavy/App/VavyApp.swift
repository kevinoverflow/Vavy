import SwiftData
import SwiftUI

@main
struct VavyApp: App {
    private let container: ModelContainer
    @State private var settings: AppSettings
    @State private var content: ContentStore
    @State private var progress: ProgressStore
    @State private var speaker: Speaker
    @State private var llm: LLMService
    @State private var recorder: PronunciationRecorder
    @State private var feedback: FeedbackCenter
    @State private var router = AppRouter()

    init() {
        let container: ModelContainer
        do {
            container = try ModelContainer(for: ActivityRecord.self, CardState.self, XPEvent.self, ToneSlip.self, ToneAttempt.self, SavedConversation.self)
        } catch {
            // A broken store should not brick the app; fall back to memory for this launch.
            container = try! ModelContainer(for: ActivityRecord.self, CardState.self, XPEvent.self, ToneSlip.self, ToneAttempt.self, SavedConversation.self,
                                            configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        }
        self.container = container
        let settings = AppSettings()
        _settings = State(initialValue: settings)
        _content = State(initialValue: ContentStore())
        _progress = State(initialValue: ProgressStore(context: container.mainContext))
        _speaker = State(initialValue: Speaker(settings: settings))
        _llm = State(initialValue: LLMService(settings: settings))
        _recorder = State(initialValue: PronunciationRecorder(settings: settings))
        _feedback = State(initialValue: FeedbackCenter(settings: settings))
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(settings)
                .environment(content)
                .environment(progress)
                .environment(speaker)
                .environment(llm)
                .environment(recorder)
                .environment(router)
                .environment(feedback)
                .task { await llm.refresh() }
        }
        .modelContainer(container)
    }
}
