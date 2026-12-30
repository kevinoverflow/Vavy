import SwiftUI

struct SpotErrorView: View {
    var activity: SpotErrorActivity
    @Environment(\.activityControls) private var controls
    @Environment(Speaker.self) private var speaker
    @Environment(AppRouter.self) private var router

    private enum Phase { case find, fix, feedback }
    @State private var index = 0
    @State private var phase: Phase = .find
    @State private var lastMiss: Int?
    @State private var missed: Set<Int> = []
    @State private var wrongTone: Tone?
    @State private var firstTry = true
    @State private var score = 0
    @State private var misses = 0

    private var total: Int { activity.items.count }
    private var done: Bool { index >= total }
    private var item: SpotErrorActivity.Item { activity.items[min(index, total - 1)] }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            ActivityHeader(progress: Double(index) / Double(total), counter: "\(min(index + 1, total))/\(total)",
                           fill: Palette.clay) { controls?.close() }
            if done {
                finish
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        prompt
                        sentence
                        if phase == .find, let lastMiss {
                            Text("“\(item.words[lastMiss])” is fine there. Read it aloud in your head: which word changes the meaning?")
                                .font(.vavy(14)).foregroundStyle(Palette.mutedStrong).multilineTextAlignment(.center)
                                .frame(maxWidth: .infinity)
                        }
                        if phase == .fix { toneButtons }
                        if phase == .feedback { feedback }
                    }
                    // Room for stacked diacritics (Ỗ, Ẫ) that rise above the first line's frame.
                    .padding(.top, 6)
                }
                .scrollBounceBehavior(.basedOnSize)
            }
        }
        .padding(.horizontal, 20).padding(.top, 8).padding(.bottom, 20)
        .sensoryFeedback(.error, trigger: misses)
        .sensoryFeedback(.success, trigger: phase == .feedback)
    }

    private var prompt: some View {
        VStack(alignment: .leading, spacing: 4) {
            Eyebrow("Tìm lỗi · Spot the error", color: Palette.clayText)
            Text(title).font(.vavy(22, .heavy)).fixedSize(horizontal: false, vertical: true)
            Text("Meant to say: “\(item.en)”").font(.vavy(14)).foregroundStyle(Palette.muted)
        }
    }

    private var title: String {
        switch phase {
        case .find: "One word has the wrong tone. Tap it."
        case .fix: wrongTone == nil ? "Found it! Now fix the tone." : "Not that one. Think about the meaning."
        case .feedback: "Sửa xong · Fixed"
        }
    }

    private var sentence: some View {
        FlowLayout(spacing: 8, alignment: .center) {
            ForEach(Array(item.words.enumerated()), id: \.offset) { k, word in
                let style = tileStyle(k, word)
                Button { tap(k) } label: {
                    Text(style.text).font(.vavy(24, .heavy)).strikethrough(style.strike)
                        .foregroundStyle(style.fg)
                        .padding(.horizontal, 14).frame(minWidth: 52, minHeight: 56)
                        .background(style.bg, in: .rect(cornerRadius: 14))
                        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(style.border, lineWidth: 2))
                }
                .buttonStyle(.plain)
                .allowsHitTesting(phase == .find)
            }
            if let punct = item.punct { Text(punct).font(.vavy(24, .heavy)).padding(.bottom, 12) }
        }
        .padding(.horizontal, 16).padding(.vertical, 22)
        .frame(maxWidth: .infinity)
        .card(radius: 22)
    }

    private func tileStyle(_ k: Int, _ word: String) -> (text: String, bg: Color, border: Color, fg: Color, strike: Bool) {
        let isErr = k == item.index
        if isErr && phase == .feedback { return (item.correct, Palette.mint, Palette.green, Palette.greenInk, false) }
        if isErr && phase == .fix { return (word, Palette.blush, Palette.clay, Palette.clayInk, true) }
        if missed.contains(k) { return (word, Palette.surface, Palette.lineStrong, Palette.muted, false) }
        return (word, Palette.surfaceSunken, Palette.surfaceSunken, Palette.ink, false)
    }

    private var toneButtons: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Which tone should **\(item.wrong)** have?").font(.vavy(14, .semibold))
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                ForEach(Tone.allCases) { tone in
                    let tried = wrongTone == tone
                    Button { pickTone(tone) } label: {
                        VStack(spacing: 4) {
                            ContourView(values: tone.referenceContour, lineWidth: 3).frame(width: 44, height: 18)
                            Text(tone.name).font(.vavy(14, .bold))
                            Text(tone.shortMark).font(.vavy(11)).foregroundStyle(Palette.muted)
                        }
                        .foregroundStyle(Palette.ink)
                        .frame(maxWidth: .infinity, minHeight: 72)
                        .background(tried ? Palette.blush : Palette.surface, in: .rect(cornerRadius: 14))
                        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(tried ? Palette.clay : Palette.line, lineWidth: 2))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(tone.name) tone")
                }
            }
        }
    }

    private var feedback: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(firstTry ? "Chính xác! First try." : "Đúng rồi, after a few tries.").font(.vavy(18, .heavy))
                .foregroundStyle(firstTry ? Palette.greenInk : Palette.goldInk)
            Text(item.fixed).font(.vavy(20, .heavy))
            Text("With \(Text(item.wrong).bold()) the sentence said \(item.literal), because \(Text(item.wrong).bold()) means “\(item.wrongMeaning)”. \(Text(item.correct).bold()) takes the \(Text(item.tone.name).bold()) tone.")
                .font(.vavy(14)).lineSpacing(3)
            HStack(spacing: 10) {
                Button("Nghe · Listen") { speaker.speak(item.fixed) }.buttonStyle(.secondary)
                Button("Tiếp · Next", action: next).buttonStyle(PrimaryButtonStyle(fill: Palette.night, height: 52))
            }
        }
        .padding(16)
        .background(firstTry ? Palette.mint : Palette.goldSoft, in: .rect(cornerRadius: 18))
        .accessibilityElement(children: .contain)
    }

    private var finish: some View {
        FinishView(symbol: "", big: "\(score)/\(total)", title: "Mắt tinh lắm!",
                   message: "Sharp eyes. Errors fixed on the first try: \(score) of \(total). Wrong taps: \(misses).",
                   tint: Palette.clayText) {
            Button("Chơi lại · Play again", action: restart).buttonStyle(.primary(Palette.clay))
            Button("Về trang chủ · Home") { controls?.close() }
                .font(.vavy(15, .bold)).foregroundStyle(Palette.greenText).frame(minHeight: 44)
        }
    }

    private func tap(_ k: Int) {
        guard phase == .find else { return }
        if k == item.index {
            withAnimation(.snappy) { phase = .fix; lastMiss = nil }
        } else if !missed.contains(k) {
            missed.insert(k); lastMiss = k; misses += 1; firstTry = false
        }
    }

    private func pickTone(_ tone: Tone) {
        if tone == item.tone {
            if firstTry { score += 1 }
            withAnimation(.snappy) { phase = .feedback }
            speaker.speak(item.fixed)
        } else {
            wrongTone = tone; firstTry = false
        }
    }

    private func next() {
        withAnimation(.snappy) {
            index += 1; phase = .find; lastMiss = nil; missed = []; wrongTone = nil; firstTry = true
        }
        if index >= total { controls?.finish(score, total, score * 2) }
    }

    private func restart() {
        index = 0; phase = .find; lastMiss = nil; missed = []; wrongTone = nil; firstTry = true; score = 0; misses = 0
    }
}
