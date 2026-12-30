import SwiftUI

struct RootView: View {
    @Environment(AppRouter.self) private var router
    @Environment(ProgressStore.self) private var progress
    @Environment(Speaker.self) private var speaker
    @Environment(FeedbackCenter.self) private var feedback
    @Environment(AppSettings.self) private var settings

    var body: some View {
        @Bindable var router = router
        TabView(selection: $router.tab) {
            Tab("Học", systemImage: "house.fill", value: AppRouter.Tab.home) {
                NavigationStack { HomeView() }
            }
            Tab("Thanh điệu", systemImage: "waveform.path", value: AppRouter.Tab.tones) {
                NavigationStack { TonesTab() }
            }
            Tab("Hội thoại", systemImage: "bubble.left.and.bubble.right.fill", value: AppRouter.Tab.conversation) {
                NavigationStack { ConversationHubView() }
            }
            Tab("Từ vựng", systemImage: "rectangle.on.rectangle", value: AppRouter.Tab.vocab) {
                NavigationStack { VocabView() }
            }
            Tab("Mẫu câu", systemImage: "book.closed.fill", value: AppRouter.Tab.phrases) {
                NavigationStack { PhrasebookListView() }
            }
        }
        .tint(Palette.greenText)
        .font(.vavy(16))
        .fullScreenCover(item: $router.session) { session in
            ActivityHost(session: session)
        }
        .fullScreenCover(item: $router.roleplay) { request in
            AIRoleplayView(conversation: request.conversation, roleplay: request.roleplay, savedID: request.savedID)
        }
        .wordLookupPresenter(active: router.session == nil && router.roleplay == nil)
        .sheet(isPresented: $router.showSettings) {
            NavigationStack { SettingsView() }
        }
        .onAppear { feedback.contextProvider = feedbackContext }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didReceiveMemoryWarningNotification)) { _ in
            Task { await VieNeuSynthesizer.shared.unload() }
        }
    }

    /// What was on screen when feedback was captured, so it can be reproduced.
    private func feedbackContext() -> [String: String] {
        var context = FeedbackCenter.baseContext()
        context["screen.tab"] = "\(router.tab)"
        if let session = router.session {
            context["screen.activity"] = "\(session.packID)/\(session.activity.id) (\(session.activity.kind.rawValue))"
        }
        if let roleplay = router.roleplay {
            context["screen.roleplay"] = "\(roleplay.conversation.partner.name): \(roleplay.roleplay.setting)"
        }
        if let lookup = router.lookup { context["screen.lookup"] = lookup.word }
        if router.showSettings { context["screen.sheet"] = "settings" }
        context["settings.dialect"] = settings.dialect.rawValue
        context["settings.llm"] = settings.llmProvider.rawValue
        context["xp.today"] = "\(progress.xp())"
        return context
    }
}

/// Hosts one activity full screen and records its completion.
struct ActivityHost: View {
    let session: ActivitySession
    @Environment(AppRouter.self) private var router
    @Environment(ProgressStore.self) private var progress
    @Environment(Speaker.self) private var speaker

    var body: some View {
        content
            .environment(\.activityControls, ActivityControls(
                close: { speaker.stop(); router.session = nil },
                finish: { score, total, xp in
                    if session.recordsProgress {
                        progress.recordCompletion(pack: session.packID, activity: session.activity.id, score: score, total: total, xp: xp)
                    } else {
                        progress.addXP(xp, reason: session.activity.id)
                    }
                }))
            .pageBackground()
            .wordLookupPresenter(active: true)
    }

    @ViewBuilder private var content: some View {
        switch session.activity {
        case .quiz(let a): QuizView(activity: a)
        case .spotError(let a): SpotErrorView(activity: a)
        case .buildSentence(let a): BuildSentenceView(activity: a, glossary: session.glossary)
        case .conversation(let a): ScriptedConversationView(activity: a)
        case .phrasebook(let a): NavigationStack { PhrasebookView(activity: a, packTitle: session.packTitle) }
        case .vocab(let a): VocabSessionView(cards: a.cards.map { LearningPath.DeckCard(packID: session.packID, card: $0) },
                                             deckTitle: a.title?.vi ?? session.packTitle.vi, completesActivity: true)
        case .toneExplorer(let a): NavigationStack { ToneExplorerView(activity: a) }
        }
    }
}

/// Presents word lookups from whichever level is on top. A sheet can't be presented from the
/// root while a full-screen cover is up, so covers attach their own presenter.
private struct WordLookupPresenter: ViewModifier {
    var active: Bool
    @Environment(AppRouter.self) private var router

    func body(content: Content) -> some View {
        content.sheet(item: Binding(
            get: { active ? router.lookup : nil },
            set: { router.lookup = $0 }
        )) { request in
            WordLookupSheet(request: request)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
    }
}

extension View {
    func wordLookupPresenter(active: Bool) -> some View {
        modifier(WordLookupPresenter(active: active))
    }
}
