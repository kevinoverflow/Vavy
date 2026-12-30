import SwiftUI

/// A scripted scene: the partner speaks, the learner says the next line, and each syllable is checked.
struct ScriptedConversationView: View {
    var activity: ConversationActivity

    @Environment(\.activityControls) private var controls
    @Environment(AppRouter.self) private var router
    @Environment(Speaker.self) private var speaker
    @Environment(ProgressStore.self) private var progress
    @Environment(AppSettings.self) private var settings
    @Environment(PronunciationRecorder.self) private var recorder

    private enum Phase { case prompt, recording, result, done }
    @State private var turnIndex = 0
    @State private var phase: Phase = .prompt
    @State private var attempts = 0
    @State private var retries = 0
    @State private var passed: [Int: Int] = [:]     // turn → attempts needed
    @State private var skipped: Set<Int> = []
    @State private var result: PronunciationResult?
    @State private var confusions: [(word: String, expected: Tone, heard: Tone)] = []

    private var turns: [ConversationActivity.Turn] { activity.turns }
    private var turn: ConversationActivity.Turn { turns[min(turnIndex, turns.count - 1)] }
    private var dialect: Dialect { activity.dialect ?? settings.dialect }

    var body: some View {
        VStack(spacing: 0) {
            topBar
            chat
            panel
        }
        .onAppear { speaker.speak(turns.first?.partner.vi ?? "", dialect: dialect) }
        .onDisappear { speaker.stop(); recorder.cancel() }
    }

    // MARK: Top bar

    private var topBar: some View {
        HStack(spacing: 10) {
            CircleIconButton(systemName: "chevron.left", label: "Back", filled: false) { controls?.close() }
            Text(activity.partner.avatarInitial).font(.vavy(15, .heavy)).foregroundStyle(Palette.clayText)
                .frame(width: 40, height: 40).background(Palette.blush, in: .circle)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) {
                Text("\(activity.partner.name)\(activity.partner.place.map { " · \($0)" } ?? "")").font(.vavy(16, .bold))
                Text("Hội thoại · \(dialect.shortLabel)").font(.vavy(12)).foregroundStyle(Palette.muted)
            }
            Spacer()
            Text("Lượt \(min(turnIndex + 1, turns.count))/\(turns.count)").font(.vavy(12, .bold))
                .foregroundStyle(Palette.greenInk)
                .padding(.horizontal, 10).padding(.vertical, 6)
                .background(Palette.mint, in: .capsule)
        }
        .padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 12)
        .background(Palette.surface)
        .overlay(alignment: .bottom) { Rectangle().fill(Palette.line).frame(height: 1) }
    }

    // MARK: Chat

    private var chat: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(0..<min(turnIndex + 1, turns.count), id: \.self) { k in
                        PartnerBubble(vi: turns[k].partner.vi, en: turns[k].partner.en, dialect: dialect)
                        if let tries = passed[k] {
                            UserBubble(vi: turns[k].user.vi,
                                       meta: "✓ \(Syllables.split(turns[k].user.vi).count)/\(Syllables.split(turns[k].user.vi).count) tones · \(tries > 1 ? "passed on retry" : "first try")")
                        } else if skipped.contains(k) {
                            UserBubble(vi: turns[k].user.vi, meta: "Skipped", dim: true)
                        }
                    }
                    Color.clear.frame(height: 1).id("bottom")
                }
                .padding(.horizontal, 16).padding(.vertical, 14)
            }
            .onChange(of: turnIndex) { withAnimation { proxy.scrollTo("bottom") } }
            .onChange(of: passed.count) { withAnimation { proxy.scrollTo("bottom") } }
        }
    }

    // MARK: Bottom panel

    private var panel: some View {
        VStack(spacing: 14) {
            switch phase {
            case .prompt: promptPanel
            case .recording:
                ListeningPanel(text: turn.user.vi, partial: recorder.partialText, trace: recorder.liveTrace) {
                    Task { await stop() }
                }
            case .result:
                ScrollView { resultPanel }
                    .scrollBounceBehavior(.basedOnSize)
                    .frame(maxHeight: 450)
            case .done: donePanel
            }
        }
        .padding(.horizontal, 18).padding(.top, 18).padding(.bottom, 12)
        .background(Palette.surface, in: UnevenRoundedRectangle(topLeadingRadius: 26, topTrailingRadius: 26))
        .shadow(color: Palette.night.opacity(0.08), radius: 12, y: -6)
    }

    private var promptPanel: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Eyebrow("Đến lượt bạn · Your turn")
                Spacer()
                Text(turn.user.en).font(.vavy(12)).foregroundStyle(Palette.muted).multilineTextAlignment(.trailing)
            }
            FlowLayout(spacing: 6) {
                ForEach(Array(Syllables.split(turn.user.vi).enumerated()), id: \.offset) { _, s in
                    Button { router.lookUp(s, context: turn.user.vi) } label: { SyllableToneChip(text: s, tone: Tone.of(s), dialect: dialect) }
                        .buttonStyle(.plain)
                }
            }
            if let hint = turn.hint { Text(hint).font(.vavy(13)).foregroundStyle(Palette.mutedStrong) }
            HStack(spacing: 22) {
                SpeakButton(text: turn.user.vi, size: 52, fill: Palette.surface, label: "Listen to the model line", dialect: dialect)
                    .overlay(Circle().strokeBorder(Palette.line))
                RecordButton(isRecording: false) { Task { await start() } }
                Color.clear.frame(width: 52, height: 52)
            }
            .frame(maxWidth: .infinity)
            .disabled(recorder.busy)
            if case .failed(let message) = recorder.phase {
                Text(message).font(.vavy(13)).foregroundStyle(Palette.clayText)
                Button("Bỏ qua lượt này · Skip this turn", action: skip).font(.vavy(13, .bold)).foregroundStyle(Palette.greenText)
            }
        }
    }

    @ViewBuilder private var resultPanel: some View {
        if let result {
            VStack(spacing: 12) {
                SpeechReview(result: result, expected: turn.user.vi)
                if result.passed {
                    Button("Tiếp tục · Continue", action: next).buttonStyle(.primary)
                } else {
                    HStack(spacing: 10) {
                        Button("Bỏ qua · Skip", action: skip).buttonStyle(.secondary)
                        Button("Thử lại · Retry", action: retry).buttonStyle(.primary)
                    }
                }
            }
        }
    }

    private var donePanel: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Xong hội thoại!").font(.vavy(22, .heavy))
            Text("\(passed.count) of \(turns.count) turns passed, \(retries) retries.").font(.vavy(14)).foregroundStyle(Palette.mutedStrong)
            if !confusions.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Eyebrow("Thanh cần luyện · Tones to drill")
                    ForEach(Array(confusions.enumerated()), id: \.offset) { _, c in
                        Text("\(Text(c.word).bold()): \(c.expected.name) heard as \(c.heard.name)").font(.vavy(14))
                    }
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Palette.surfaceSunken, in: .rect(cornerRadius: 14))
            }
            HStack(spacing: 10) {
                Button("Luyện thanh") { controls?.close(); router.tab = .tones }.buttonStyle(PrimaryButtonStyle(height: 52))
                Button("Làm lại", action: restart).buttonStyle(.secondary)
            }
            if let roleplay = activity.roleplay {
                Button {
                    controls?.close()
                    router.roleplay = RoleplayRequest(conversation: activity, roleplay: roleplay)
                } label: {
                    Label("Nói tự do với AI", systemImage: "sparkles").font(.vavy(14, .bold))
                }
                .foregroundStyle(Palette.greenText)
                .frame(maxWidth: .infinity)
            }
        }
    }

    // MARK: Actions

    private func start() async {
        speaker.stop()
        result = nil
        await recorder.start()
        if recorder.isListening { withAnimation(.snappy) { phase = .recording } }
    }

    private func stop() async {
        guard recorder.phase != .processing else { return }
        await recorder.stop()
        guard recorder.phase != .idle else { return }
        let scored = recorder.assess(turn.user.vi, dialect: dialect)
        if scored.uncertainty == nil {
            attempts += 1
            progress.recordSpeech(scored)
            for v in scored.verdicts {
                if case .wrongTone(_, let heardTone) = v.status { confusions.append((v.expected, v.expectedTone, heardTone)) }
            }
        }
        result = scored
        if scored.passed { passed[turnIndex] = attempts }
        withAnimation(.snappy) { phase = .result }
    }

    private func retry() {
        speaker.stop()
        if result?.uncertainty == nil { retries += 1 }
        recorder.reset()
        withAnimation(.snappy) { phase = .prompt }
    }

    private func skip() {
        skipped.insert(turnIndex)
        recorder.reset()
        next()
    }

    private func next() {
        speaker.stop()
        result = nil
        attempts = 0
        recorder.reset()
        if turnIndex + 1 >= turns.count {
            withAnimation(.snappy) { phase = .done }
            controls?.finish(passed.count, turns.count, passed.count * 2)
        } else {
            withAnimation(.snappy) {
                turnIndex += 1
                phase = .prompt
            }
            speaker.speak(turns[turnIndex].partner.vi, dialect: dialect)
        }
    }

    private func restart() {
        turnIndex = 0; phase = .prompt; attempts = 0; retries = 0; passed = [:]; skipped = []; confusions = []; result = nil
        speaker.speak(turns.first?.partner.vi ?? "", dialect: dialect)
    }
}

// MARK: - Bubbles

struct PartnerBubble: View {
    var vi: String
    var en: String?
    var fix: String?
    var dialect: Dialect?
    @Environment(AppRouter.self) private var router

    var body: some View {
        HStack(alignment: .bottom, spacing: 8) {
            VStack(alignment: .leading, spacing: 4) {
                FlowLayout(spacing: 4, lineSpacing: 2) {
                    ForEach(Array(vi.split(separator: " ").enumerated()), id: \.offset) { _, word in
                        Text(word).font(.vavy(16, .semibold))
                            .onTapGesture { router.lookUp(Syllables.split(String(word)).first ?? String(word), context: vi) }
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(vi)
                if let en, !en.isEmpty { Text(en).font(.vavy(13)).foregroundStyle(Palette.muted) }
                if let fix {
                    Label { Text(fix).font(.vavy(13)) } icon: { Image(systemName: "pencil.line") }
                        .foregroundStyle(Palette.goldInk)
                        .padding(8)
                        .background(Palette.goldSoft, in: .rect(cornerRadius: 10))
                }
            }
            .padding(.horizontal, 12).padding(.vertical, 10)
            .background(Palette.surface, in: UnevenRoundedRectangle(topLeadingRadius: 18, bottomLeadingRadius: 6, bottomTrailingRadius: 18, topTrailingRadius: 18))
            .overlay(UnevenRoundedRectangle(topLeadingRadius: 18, bottomLeadingRadius: 6, bottomTrailingRadius: 18, topTrailingRadius: 18).strokeBorder(Palette.line))
            SpeakButton(text: vi, label: "Play line", dialect: dialect)
        }
        .frame(maxWidth: 340, alignment: .leading)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct UserBubble: View {
    var vi: String
    var meta: String?
    var dim = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(vi).font(.vavy(16, .semibold))
            if let meta { Text(meta).font(.vavy(12)).foregroundStyle(Palette.onGreenMuted) }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 12).padding(.vertical, 10)
        .background(dim ? Palette.mutedStrong : Palette.green,
                    in: UnevenRoundedRectangle(topLeadingRadius: 18, bottomLeadingRadius: 18, bottomTrailingRadius: 6, topTrailingRadius: 18))
        .frame(maxWidth: 320, alignment: .trailing)
        .frame(maxWidth: .infinity, alignment: .trailing)
    }
}
