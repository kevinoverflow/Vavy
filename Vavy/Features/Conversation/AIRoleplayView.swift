import SwiftUI

/// Open-ended conversation with the configured LLM playing the scene partner.
struct AIRoleplayView: View {
    var conversation: ConversationActivity
    var roleplay: ConversationActivity.Roleplay
    var savedID: UUID?

    @Environment(\.dismiss) private var dismiss
    @Environment(LLMService.self) private var llm
    @Environment(Speaker.self) private var speaker
    @Environment(AppSettings.self) private var settings
    @Environment(ProgressStore.self) private var progress
    @Environment(PronunciationRecorder.self) private var recorder

    private typealias Line = RoleplayLine

    @State private var conversationID = UUID()
    @State private var lines: [Line] = []
    @State private var history: [LLMMessage] = []
    @State private var input = ""
    @State private var streaming: String?
    @State private var error: String?
    @State private var suggestion: TutorPrompts.RoleplayReply?
    @State private var finished = false
    @State private var autoSpeak = true
    @State private var showGoals = true
    @FocusState private var inputFocused: Bool

    private var dialect: Dialect { conversation.dialect ?? settings.dialect }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if showGoals { goals }
                transcript
                composer
            }
            .pageBackground()
            .navigationTitle(conversation.partner.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Palette.green, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { speaker.stop(); recorder.cancel(); dismiss() } label: { Image(systemName: "xmark") }
                        .accessibilityLabel("Close")
                }
                ToolbarItemGroup(placement: .primaryAction) {
                    Button {
                        autoSpeak.toggle()
                        if !autoSpeak { speaker.stop() }
                    } label: {
                        Image(systemName: autoSpeak ? "speaker.wave.2.fill" : "speaker.slash.fill")
                    }
                    .accessibilityLabel(autoSpeak ? "Mute replies" : "Read replies aloud")
                    Button { withAnimation { showGoals.toggle() } } label: { Image(systemName: "target") }
                        .accessibilityLabel("Show goals")
                }
            }
        }
        .wordLookupPresenter(active: true)
        .onDisappear { speaker.stop() }
        .task { await begin() }
    }

    private var goals: some View {
        VStack(alignment: .leading, spacing: 6) {
            Eyebrow("Mục tiêu · Your goals", color: Palette.onGreenMuted)
            ForEach(roleplay.goals, id: \.self) { goal in
                Label(goal, systemImage: finished ? "checkmark.circle.fill" : "circle").font(.vavy(13))
            }
            Text("\(roleplay.setting) · \(dialect.shortLabel)").font(.vavy(12)).foregroundStyle(Palette.onGreenMuted)
        }
        .foregroundStyle(.white)
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.green)
    }

    private var transcript: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(lines) { line in
                        if line.fromUser {
                            UserBubble(vi: line.vi)
                        } else {
                            PartnerBubble(vi: line.vi, en: settings.showEnglish ? line.en : nil, fix: line.fix, dialect: dialect)
                        }
                    }
                    if let streaming {
                        HStack {
                            Text(streaming.isEmpty ? "…" : TutorPrompts.parseRoleplay(streaming).vi)
                                .font(.vavy(16, .semibold)).foregroundStyle(Palette.muted)
                                .padding(12).card(radius: 18)
                            Spacer()
                        }
                    }
                    if let error {
                        VStack(alignment: .leading, spacing: 6) {
                            Label(error, systemImage: "exclamationmark.triangle.fill").font(.vavy(13)).foregroundStyle(Palette.clayText)
                            if history.last?.role == .user {
                                Button("Thử lại · Retry") { Task { await respond() } }.font(.vavy(13, .bold))
                            }
                        }
                    }
                    if finished {
                        Label("Hoàn thành cảnh! Scene complete, +5 XP", systemImage: "party.popper.fill")
                            .font(.vavy(15, .bold)).foregroundStyle(Palette.greenInk)
                            .padding(12).frame(maxWidth: .infinity)
                            .background(Palette.mint, in: .rect(cornerRadius: 14))
                    }
                    Color.clear.frame(height: 1).id("end")
                }
                .padding(16)
            }
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: lines.count) { withAnimation { proxy.scrollTo("end") } }
            .onChange(of: streaming) { proxy.scrollTo("end") }
        }
    }

    private var composer: some View {
        VStack(spacing: 10) {
            if recorder.isListening {
                ListeningPanel(text: nil, partial: recorder.partialText, trace: recorder.liveTrace) {
                    Task { await stopListening() }
                }
            } else {
                if let suggestion {
                    Button { input = suggestion.vi; self.suggestion = nil; inputFocused = true } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Gợi ý: \(suggestion.vi)").font(.vavy(14, .semibold))
                            if !suggestion.en.isEmpty { Text(suggestion.en).font(.vavy(12)).foregroundStyle(Palette.muted) }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(10)
                        .background(Palette.mint, in: .rect(cornerRadius: 12))
                    }
                    .buttonStyle(.plain)
                }
                if case .failed(let message) = recorder.phase {
                    Text(message).font(.vavy(12)).foregroundStyle(Palette.clayText).frame(maxWidth: .infinity, alignment: .leading)
                }
                HStack(spacing: 8) {
                    Button { Task { await hint() } } label: {
                        Image(systemName: "lightbulb").font(.system(size: 17, weight: .semibold))
                            .frame(width: 44, height: 44).foregroundStyle(Palette.goldInk)
                            .background(Palette.goldSoft, in: .circle)
                    }
                    .accessibilityLabel("Suggest what to say")
                    .disabled(streaming != nil)
                    TextField("Nói hoặc gõ tiếng Việt…", text: $input, axis: .vertical)
                        .font(.vavy(16))
                        .lineLimit(1...4)
                        .focused($inputFocused)
                        .padding(.horizontal, 14).padding(.vertical, 10)
                        .card(radius: 22)
                        .submitLabel(.send)
                        .onSubmit(send)
                    if input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        RecordButton(isRecording: false, size: 48) { Task { await startListening() } }
                    } else {
                        Button(action: send) {
                            Image(systemName: "arrow.up").font(.system(size: 18, weight: .bold)).foregroundStyle(.white)
                                .frame(width: 48, height: 48).background(Palette.green, in: .circle)
                        }
                        .accessibilityLabel("Send")
                        .disabled(streaming != nil)
                    }
                }
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
        .background(Palette.surface)
        .overlay(alignment: .top) { Rectangle().fill(Palette.line).frame(height: 1) }
    }

    // MARK: Flow

    private func begin() async {
        guard history.isEmpty else { return }
        if let savedID, let saved = progress.savedConversation(savedID) {
            conversationID = savedID
            lines = saved.lines
            history = saved.history
            finished = saved.finished
            if !history.isEmpty {
                if history.last?.role == .user { await respond() }
                return
            }
        }
        history = [.system(TutorPrompts.roleplaySystem(partner: conversation.partner, roleplay: roleplay, dialect: dialect))]
        if let opening = roleplay.opening {
            history.append(.user("(The learner arrives.)"))
            history.append(.assistant("VI: \(opening)\nEN: \nFIX: NONE"))
            lines.append(Line(fromUser: false, vi: opening))
            if autoSpeak { speaker.speak(opening, dialect: dialect) }
        } else {
            history.append(.user("(The learner arrives. Greet them and start the scene.)"))
            await respond()
        }
    }

    private func send() {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, streaming == nil else { return }
        input = ""
        suggestion = nil
        lines.append(Line(fromUser: true, vi: text))
        history.append(.user(text))
        persist()
        Task { await respond() }
    }

    private func respond() async {
        error = nil
        streaming = ""
        do {
            for try await delta in try llm.stream(history) { streaming? += delta }
            let raw = streaming ?? ""
            let reply = TutorPrompts.parseRoleplay(raw)
            history.append(.assistant(raw))
            lines.append(Line(fromUser: false, vi: reply.vi, en: reply.en, fix: reply.fix))
            if autoSpeak { speaker.speak(reply.vi, dialect: dialect) }
            progress.addXP(1, reason: "roleplay")
            if reply.done && !finished {
                finished = true
                progress.addXP(5, reason: "roleplay-done")
            }
            persist()
        } catch {
            self.error = error.localizedDescription
        }
        streaming = nil
    }

    /// Keeps a copy once the learner has said something, so the chat can be reread or continued later.
    private func persist() {
        guard lines.contains(where: \.fromUser) else { return }
        progress.saveConversation(id: conversationID, scene: conversation, lines: lines, history: history, finished: finished)
    }

    private func hint() async {
        do {
            let text = try await llm.complete(history + [.user(TutorPrompts.roleplayHintRequest)], temperature: 0.5)
            suggestion = TutorPrompts.parseRoleplay(text)
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func startListening() async {
        speaker.stop()
        inputFocused = false
        await recorder.start(hints: lines.last.map { Syllables.split($0.vi) } ?? [])
    }

    private func stopListening() async {
        let heard = await recorder.stop()
        let text = heard?.text.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        recorder.reset()
        if !text.isEmpty { input = text }
    }
}
