import SwiftUI

/// Từ vựng tab: today's due cards across unlocked units.
struct VocabView: View {
    @Environment(ContentStore.self) private var content
    @Environment(ProgressStore.self) private var progress
    @State private var practiceAll = false
    @State private var sessionID = UUID()

    var body: some View {
        let path = LearningPath(content: content, progress: progress)
        let due = path.dueCards()
        Group {
            if !due.isEmpty || practiceAll {
                VocabSessionView(cards: due.isEmpty ? Array(path.allCards().shuffled().prefix(15)) : due,
                                 deckTitle: due.isEmpty ? "Luyện thêm · Extra practice" : "Ôn tập hôm nay · Due today",
                                 completesActivity: false,
                                 onRestart: { practiceAll = false; sessionID = UUID() })
                    .id(sessionID)
            } else {
                caughtUp(total: path.allCards().count, learned: path.allCards().filter { progress.isLearned($0.key) }.count)
            }
        }
        .pageBackground()
        .toolbar(.hidden, for: .navigationBar)
    }

    private func caughtUp(total: Int, learned: Int) -> some View {
        FinishView(symbol: "checkmark", big: nil, title: "Xong hết rồi!",
                   message: "No cards are due. You have learned \(learned) of \(total) words; reviews come back on schedule.") {
            Button("Luyện thêm · Practice anyway") { practiceAll = true; sessionID = UUID() }
                .buttonStyle(.primary)
                .disabled(total == 0)
        }
    }
}

/// A flashcard session where a card only counts after the learner says it correctly.
struct VocabSessionView: View {
    var deckTitle: String
    var completesActivity: Bool
    var onRestart: (() -> Void)?
    /// Frozen at start so rating cards (which changes what's due) doesn't reshuffle the session.
    @State private var cards: [LearningPath.DeckCard]

    init(cards: [LearningPath.DeckCard], deckTitle: String, completesActivity: Bool, onRestart: (() -> Void)? = nil) {
        _cards = State(initialValue: cards)
        self.deckTitle = deckTitle
        self.completesActivity = completesActivity
        self.onRestart = onRestart
    }

    @Environment(\.activityControls) private var controls
    @Environment(AppRouter.self) private var router
    @Environment(Speaker.self) private var speaker
    @Environment(ProgressStore.self) private var progress
    @Environment(AppSettings.self) private var settings
    @Environment(PronunciationRecorder.self) private var recorder

    private enum Phase { case front, back, recording, result }
    @State private var filter: Tone?
    @State private var index = 0
    @State private var phase: Phase = .front
    @State private var reviewed = 0
    @State private var result: PronunciationResult?
    @State private var reported = false

    private var deck: [LearningPath.DeckCard] {
        guard let filter else { return cards }
        return cards.filter { $0.card.tones.contains(filter) }
    }
    private var done: Bool { index >= deck.count }
    private var current: LearningPath.DeckCard? { done ? nil : deck[index] }

    var body: some View {
        VStack(spacing: 14) {
            header
            filters.disabled(recorder.busy)
            if let card = current {
                ProgressBar(value: Double(index) / Double(max(deck.count, 1)), height: 6)
                if phase == .result {
                    ScrollView {
                        VStack(spacing: 14) {
                            Text(card.card.vi).font(.vavy(30, .heavy))
                            bottom(card)
                        }
                    }
                } else {
                    flashcard(card.card).disabled(recorder.busy)
                    bottom(card)
                }
            } else {
                finished
            }
        }
        .padding(.horizontal, 20).padding(.top, 8).padding(.bottom, 20)
        .onDisappear {
            speaker.stop()
            recorder.cancel()
            if phase == .recording || phase == .result { phase = .back; result = nil }
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            if let controls { CircleIconButton(systemName: "chevron.left", label: "Back", action: controls.close) }
            VStack(alignment: .leading, spacing: 0) {
                Text("Từ vựng").font(.vavy(22, .heavy)).accessibilityAddTraits(.isHeader)
                Text(deckTitle).font(.vavy(13)).foregroundStyle(Palette.muted)
            }
            Spacer()
            Text("\(min(index + 1, deck.count))/\(deck.count)").font(.vavy(14, .bold)).foregroundStyle(Palette.muted).monospacedDigit()
        }
    }

    private var filters: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                filterChip(nil)
                ForEach(Tone.allCases) { filterChip($0) }
            }
        }
        .accessibilityLabel("Filter by tone")
    }

    private func filterChip(_ tone: Tone?) -> some View {
        let on = filter == tone
        return Button {
            speaker.stop(); recorder.reset()
            filter = tone; index = 0; phase = .front; result = nil
        } label: {
            HStack(spacing: 5) {
                if let tone {
                    ContourView(values: tone.guide(in: settings.dialect), color: on ? .white : Palette.mutedStrong, lineWidth: 2).frame(width: 18, height: 11)
                }
                Text(tone?.name ?? "Tất cả")
            }
            .font(.vavy(13, .bold))
            .padding(.horizontal, 11).frame(minHeight: 36)
            .foregroundStyle(on ? .white : Palette.mutedStrong)
            .background(on ? Palette.green : Palette.surface, in: .capsule)
            .overlay(Capsule().strokeBorder(on ? Palette.green : Palette.line, lineWidth: 1.5))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    // MARK: Card

    private func flashcard(_ card: VocabActivity.Card) -> some View {
        Button(action: reveal) {
            VStack(spacing: 12) {
                if phase == .front {
                    Eyebrow("Tiếng Việt là gì?")
                    Text(card.en).font(.vavy(34, .heavy)).multilineTextAlignment(.center)
                    Text("Hint: \(card.tones.map(\.name).joined(separator: " + ")) tone").font(.vavy(14)).foregroundStyle(Palette.muted)
                    Text("Chạm để lật · Tap to flip").font(.vavy(13, .semibold)).foregroundStyle(Palette.greenText).padding(.top, 18)
                } else {
                    Text(card.vi).font(.vavy(card.vi.count > 6 ? 48 : 64, .heavy)).foregroundStyle(Palette.greenText)
                        .minimumScaleFactor(0.5).lineLimit(1)
                    Text(card.en).font(.vavy(16, .semibold))
                    HStack(spacing: 10) {
                        ForEach(Array(card.tones.enumerated()), id: \.offset) { _, tone in
                            ContourView(values: tone.guide(in: settings.dialect), lineWidth: 3.5).frame(width: 48, height: 26)
                        }
                        Text("Dấu \(card.tones.map(\.name).joined(separator: " · "))").font(.vavy(13, .bold))
                    }
                    .padding(.horizontal, 12).padding(.vertical, 8)
                    .background(Palette.surfaceSunken, in: .rect(cornerRadius: 12))
                    if let example = card.example {
                        VStack(spacing: 2) {
                            Text(example).font(.vavy(15, .semibold))
                            if let en = card.exampleEn { Text(en).font(.vavy(13)).foregroundStyle(Palette.muted) }
                        }
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 12)
                        .overlay(alignment: .top) { Rectangle().fill(Palette.line).frame(height: 1) }
                    }
                    Text("Tra từ · Look up").font(.vavy(13, .semibold)).foregroundStyle(Palette.greenText)
                        .onTapGesture { router.lookUp(card.vi, context: card.example, gloss: card.en) }
                        .accessibilityAddTraits(.isButton)
                }
            }
            .foregroundStyle(Palette.ink)
            .padding(22)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .card(radius: 26)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(phase == .front ? "Card: \(card.en). Flip card" : "\(card.vi), \(card.en)")
    }

    // MARK: Bottom area

    @ViewBuilder private func bottom(_ deckCard: LearningPath.DeckCard) -> some View {
        let card = deckCard.card
        switch phase {
        case .front:
            Button("Lật thẻ · Show word", action: reveal).buttonStyle(.primary)
        case .back:
            HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Nói để ghi nhớ").font(.vavy(15, .bold))
                    Text("A card only counts as learned once your pronunciation passes.").font(.vavy(12)).foregroundStyle(Palette.muted)
                }
                Spacer(minLength: 0)
                SpeakButton(text: card.vi, size: 48, fill: Palette.surface, label: "Listen", dialect: settings.dialect)
                RecordButton(isRecording: false, size: 56) { Task { await startRecording() } }
            }
            .padding(.horizontal, 14).padding(.vertical, 12)
            .card(radius: 18)
            .disabled(recorder.busy)
            recorderError
        case .recording:
            ListeningPanel(text: nil, partial: recorder.partialText, trace: recorder.liveTrace) {
                Task { await stopRecording(card.vi) }
            }
        case .result:
            if let result { SpeechReview(result: result, expected: card.vi) }
            if let result, result.passed {
                ratings(deckCard)
            } else {
                retryPanel
            }
        }
    }

    @ViewBuilder private var recorderError: some View {
        if case .failed(let message) = recorder.phase {
            VStack(alignment: .leading, spacing: 8) {
                Text(message).font(.vavy(13)).foregroundStyle(Palette.clayText)
                Button("Ôn sau · Review later (not counted)") { rate(.again) }
                    .font(.vavy(13, .bold)).foregroundStyle(Palette.greenText)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func ratings(_ deckCard: LearningPath.DeckCard) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label {
                Text("Đạt: \(deckCard.card.vi). How well did you remember it?")
            } icon: {
                FeedbackMark(correct: true, size: 24)
            }
            .font(.vavy(14, .bold)).foregroundStyle(Palette.greenInk)
            HStack(spacing: 8) {
                ForEach(ProgressStore.Rating.allCases) { rating in
                    Button { rate(rating) } label: {
                        VStack(spacing: 2) {
                            Text(rating.label).font(.vavy(15, .heavy))
                            Text(ProgressStore.intervalLabel(minutes: progress.preview(rating, key: deckCard.key)))
                                .font(.vavy(11)).foregroundStyle(Palette.muted)
                        }
                        .frame(maxWidth: .infinity, minHeight: 58)
                        .foregroundStyle(rating == .again ? Palette.clayText : (rating == .good ? Palette.greenInk : Palette.ink))
                        .background(Palette.surface, in: .rect(cornerRadius: 14))
                        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(
                            rating == .again ? Palette.clay : (rating == .good ? Palette.green : Palette.line), lineWidth: 1.5))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(rating.english), next review in \(ProgressStore.intervalLabel(minutes: progress.preview(rating, key: deckCard.key)))")
                }
            }
        }
    }

    private var retryPanel: some View {
        VStack(spacing: 8) {
            Button("Thử lại · Retry") {
                speaker.stop()
                phase = .back; result = nil; recorder.reset()
            }.buttonStyle(.primary)
            Button("Ôn sau · Review later") { rate(.again) }
                .font(.vavy(13, .bold)).foregroundStyle(Palette.greenText)
                .frame(maxWidth: .infinity, minHeight: 44)
        }
    }

    private var finished: some View {
        FinishView(symbol: "checkmark", big: nil, title: "Hết thẻ rồi!",
                   message: "\(reviewed) cards reviewed, each one spoken and passed.") {
            Button("Ôn lại · Review again") {
                if let onRestart { onRestart() } else { index = 0; phase = .front; reviewed = 0 }
            }
            .buttonStyle(.primary)
            Button("Dùng trong hội thoại →") {
                controls?.close()
                router.tab = .conversation
            }
            .font(.vavy(15, .bold)).foregroundStyle(Palette.greenText).frame(minHeight: 44)
        }
        .onAppear {
            if completesActivity && !reported {
                reported = true
                controls?.finish(reviewed, cards.count, 0)
            }
        }
    }

    // MARK: Actions

    private func reveal() {
        guard phase == .front, let card = current?.card else { return }
        withAnimation(.snappy) { phase = .back }
        speaker.reference(card.vi, dialect: settings.dialect)
    }

    private func startRecording() async {
        speaker.stop()
        result = nil
        await recorder.start()
        if recorder.isListening { phase = .recording }
    }

    private func stopRecording(_ expected: String) async {
        guard recorder.phase != .processing else { return }
        await recorder.stop()
        guard recorder.phase != .idle else { return }
        let scored = recorder.assess(expected, dialect: settings.dialect)
        progress.recordSpeech(scored)
        result = scored
        withAnimation(.snappy) { phase = .result }
    }

    private func rate(_ rating: ProgressStore.Rating) {
        guard let deckCard = current else { return }
        speaker.stop()
        if rating == .again && result?.passed != true {
            // Not passed: schedule a quick retry without counting it as learned.
            if let result, result.uncertainty == nil {
                progress.rate(.again, key: deckCard.key, counted: false)
            }
        } else {
            progress.rate(rating, key: deckCard.key)
            reviewed += 1
        }
        recorder.reset()
        result = nil
        withAnimation(.snappy) {
            index += 1
            phase = .front
        }
    }
}
