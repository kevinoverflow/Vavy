import SwiftUI

/// Tones tab: the first tone explorer found in the lesson content.
struct TonesTab: View {
    @Environment(ContentStore.self) private var content
    @Environment(ProgressStore.self) private var progress

    var body: some View {
        if let (pack, activity) = LearningPath(content: content, progress: progress).toneExplorer() {
            ToneExplorerView(activity: activity, packID: pack.id, showsAlphabet: true)
        } else {
            ContentUnavailableView("No tone lesson", systemImage: "waveform.path",
                                   description: Text("Add a lesson pack with a toneExplorer activity."))
        }
    }
}

struct ToneExplorerView: View {
    var activity: ToneExplorerActivity
    /// When shown outside an activity session (the Tones tab), progress is recorded against this pack.
    var packID: String?
    /// Adds the Chữ cái (alphabet) mode; only the Tones tab shows it, not the lesson activity.
    var showsAlphabet = false

    @Environment(\.activityControls) private var controls
    @Environment(Speaker.self) private var speaker
    @Environment(ProgressStore.self) private var progress

    @Environment(AppSettings.self) private var settings
    private enum Mode { case explore, practice, speak, alphabet }
    @State private var mode: Mode = .explore
    @State private var selected = 3
    @State private var target = 0
    @State private var answer: Int?
    @State private var score = 0
    @State private var rounds = 0
    @State private var goalReported = false

    private var words: [ToneExplorerActivity.ToneWord] { activity.words }
    private var goal: Int { activity.practiceGoal ?? 5 }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header
                modePicker
                if mode == .alphabet {
                    AlphabetView()
                } else if mode == .speak {
                    SpeakingTrainer(words: words).id(activity.id)
                } else {
                    Group {
                        if mode == .explore { exploreCard } else { practiceCard }
                    }
                    .frame(minHeight: 300)
                    grid
                    if let tip = activity.tip {
                        Text("**Mẹo · Tip:** \(tip)").font(.vavy(13)).foregroundStyle(Palette.muted).lineSpacing(2)
                    }
                }
            }
            .padding(.horizontal, 20).padding(.top, 12).padding(.bottom, 28)
        }
        .pageBackground()
        .toolbar(.hidden, for: .navigationBar)
        .onAppear { selected = min(selected, max(words.count - 1, 0)) }
    }

    private var header: some View {
        HStack(spacing: 10) {
            if let controls {
                CircleIconButton(systemName: "chevron.left", label: "Back", action: controls.close)
            }
            VStack(alignment: .leading, spacing: 0) {
                Text(activity.title?.vi ?? "Thanh điệu").font(.vavy(22, .heavy)).accessibilityAddTraits(.isHeader)
                if mode == .alphabet {
                    Text("29 letters, 12 of them vowels").font(.vavy(13)).foregroundStyle(Palette.muted)
                } else {
                    Text("\(words.count) tones, one syllable: **\(activity.syllable)**").font(.vavy(13)).foregroundStyle(Palette.muted)
                }
            }
            Spacer()
            if mode == .practice {
                Text("\(score)/\(goal)").font(.vavy(14, .bold)).foregroundStyle(Palette.greenText)
                    .accessibilityLabel("\(score) of \(goal) correct")
            }
        }
    }

    private var modePicker: some View {
        HStack(spacing: 4) {
            segment("Khám phá", "Explore", isOn: mode == .explore) { mode = .explore }
            segment("Luyện nghe", "Listen", isOn: mode == .practice) {
                mode = .practice
                if answer == nil && rounds == 0 { newTarget() }
            }
            segment("Luyện nói", "Speak", isOn: mode == .speak) { speaker.stop(); mode = .speak }
            if showsAlphabet {
                segment("Chữ cái", "Alphabet", isOn: mode == .alphabet) { mode = .alphabet }
            }
        }
        .padding(4)
        .background(Palette.line, in: .rect(cornerRadius: 14))
    }

    private func segment(_ vi: String, _ en: String, isOn: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 0) {
                Text(vi).font(.vavy(14, .bold)).lineLimit(1).minimumScaleFactor(0.7)
                Text(en).font(.vavy(11, .medium)).opacity(0.8)
            }
            .frame(maxWidth: .infinity, minHeight: 48)
            .foregroundStyle(isOn ? Palette.greenText : Palette.mutedStrong)
            .background(isOn ? Palette.surface : .clear, in: .rect(cornerRadius: 11))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    // MARK: Explore

    private var exploreCard: some View {
        let word = words[selected]
        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(word.word).font(.vavy(64, .heavy)).foregroundStyle(Palette.greenText)
                    Text("“\(word.meaning)”").font(.vavy(16, .semibold))
                }
                Spacer()
                SpeakButton(text: word.word, size: 56, fill: Palette.green, foreground: .white, label: "Play this tone", dialect: settings.dialect)
            }
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Eyebrow("Cao độ · Pitch")
                    Spacer()
                    Text(word.tone.spoken(in: settings.dialect).contourCode.uppercased()).font(.vavy(11, .semibold)).foregroundStyle(Palette.muted)
                }
                ZStack {
                    VStack(spacing: 0) {
                        ForEach(0..<3) { i in
                            if i > 0 { Spacer() }
                            Rectangle().fill(Palette.lineStrong).frame(height: 0.6)
                        }
                    }
                    .padding(.vertical, 14)
                    ContourView(values: word.tone.guide(in: settings.dialect), lineWidth: 4)
                }
                .frame(height: 70)
                .accessibilityElement()
                .accessibilityLabel("Pitch contour of the \(word.tone.name) tone: \(word.tone.spoken(in: settings.dialect).contourCode)")
            }
            .padding(.horizontal, 12).padding(.vertical, 10)
            .background(Palette.surfaceSunken, in: .rect(cornerRadius: 14))
            VStack(alignment: .leading, spacing: 2) {
                Text("\(Text("Dấu \(word.tone.name)").bold()) \(Text("· \(word.tone.markLabel)").foregroundStyle(Palette.muted))")
                    .font(.vavy(15))
                Text(word.tone.spoken(in: settings.dialect).description).font(.vavy(14)).foregroundStyle(Palette.mutedStrong)
            }
        }
        .padding(20)
        .card(radius: 22)
    }

    // MARK: Practice

    private var practiceCard: some View {
        let correct = answer.map(matches) == true
        return VStack(spacing: 16) {
            HStack {
                Eyebrow("Nghe và chọn", color: Palette.onGreenMuted)
                Spacer()
                Text("Điểm \(score)/\(rounds)").font(.vavy(13)).foregroundStyle(Palette.onGreenMuted)
            }
            Button { speaker.reference(words[target].word, dialect: settings.dialect) } label: {
                Image(systemName: "speaker.wave.3.fill").font(.system(size: 36, weight: .semibold))
                    .foregroundStyle(Palette.green)
                    .frame(width: 96, height: 96)
                    .background(.white, in: .circle)
                    .overlay(Circle().strokeBorder(Color(hex: 0x3D8F78), lineWidth: 4))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Play the mystery tone")
            Text("Which “\(activity.syllable)” did you hear? Tap a card below.")
                .font(.vavy(15)).foregroundStyle(Palette.onGreenSoft).multilineTextAlignment(.center)
            if answer != nil {
                HStack(spacing: 10) {
                    Text(correct ? "Đúng rồi! \(words[target].word) · \(words[target].tone.name)"
                                 : "Chưa đúng: it was \(words[target].word) (\(words[target].tone.name))")
                        .font(.vavy(15, .bold))
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Button("Tiếp", action: newTarget)
                        .font(.vavy(14, .bold)).foregroundStyle(.white)
                        .padding(.horizontal, 14).frame(minHeight: 40)
                        .background(Palette.night, in: .rect(cornerRadius: 10))
                }
                .foregroundStyle(correct ? Palette.greenInk : Palette.clayInk)
                .padding(.horizontal, 12).padding(.vertical, 10)
                .background(correct ? Palette.mint : Palette.blush, in: .rect(cornerRadius: 14))
                .accessibilityElement(children: .combine)
            } else {
                Color.clear.frame(height: 44)
            }
        }
        .foregroundStyle(.white)
        .padding(20)
        .background(Palette.green, in: .rect(cornerRadius: 22))
        .sensoryFeedback(trigger: answer) { _, new in
            guard let new else { return nil }
            return matches(new) ? .success : .error
        }
    }

    // MARK: Grid

    private var grid: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 10) {
            ForEach(Array(words.enumerated()), id: \.element.id) { index, word in
                let style = tileStyle(index)
                Button { pick(index) } label: {
                    VStack(spacing: 4) {
                        Text(word.word).font(.vavy(30, .heavy))
                        ContourView(values: word.tone.guide(in: settings.dialect), color: style.stroke, lineWidth: 3).frame(width: 56, height: 22)
                        Text(word.tone.name).font(.vavy(12, .semibold)).foregroundStyle(Palette.mutedStrong)
                    }
                    .foregroundStyle(Palette.ink)
                    .frame(maxWidth: .infinity, minHeight: 112)
                    .background(style.bg, in: .rect(cornerRadius: 16))
                    .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(style.border, lineWidth: 2))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(word.word), \(word.tone.name) tone")
            }
        }
    }

    private func tileStyle(_ i: Int) -> (bg: Color, border: Color, stroke: Color) {
        if mode == .explore && i == selected { return (Palette.mint, Palette.green, Palette.coral) }
        if mode == .practice, answer != nil {
            if matches(i) { return (Palette.mint, Palette.green, Palette.greenText) }
            if i == answer { return (Palette.blush, Palette.clay, Palette.clay) }
        }
        return (Palette.surface, Palette.line, Palette.muted)
    }

    private func matches(_ i: Int) -> Bool {
        i == target || (settings.dialect == .south &&
            Tone.stripTone(words[i].word) == Tone.stripTone(words[target].word) &&
            words[i].tone.spoken(in: .south) == words[target].tone.spoken(in: .south))
    }

    private func pick(_ i: Int) {
        if mode == .explore {
            selected = i
            speaker.reference(words[i].word, dialect: settings.dialect)
            return
        }
        guard answer == nil else { return }
        answer = i
        rounds += 1
        if matches(i) {
            score += 1
            progress.addXP(1, reason: "tone-listen")
            if score >= goal && !goalReported {
                goalReported = true
                reportGoal()
            }
        }
    }

    private func newTarget() {
        var next = Int.random(in: 0..<words.count)
        if words.count > 1 { while next == target && rounds > 0 { next = Int.random(in: 0..<words.count) } }
        target = next
        answer = nil
        speaker.reference(words[next].word, dialect: settings.dialect)
    }

    private func reportGoal() {
        if let controls {
            controls.finish(score, rounds, 3)
        } else if let packID {
            progress.recordCompletion(pack: packID, activity: activity.id, score: score, total: rounds, xp: 3)
        }
    }
}
