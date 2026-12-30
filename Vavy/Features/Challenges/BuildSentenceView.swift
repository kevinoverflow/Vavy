import SwiftUI

struct BuildSentenceView: View {
    var activity: BuildSentenceActivity
    var glossary: [String: String]

    @Environment(\.activityControls) private var controls
    @Environment(Speaker.self) private var speaker
    @Environment(AppRouter.self) private var router

    @State private var index = 0
    @State private var bank: [String] = []
    @State private var chosen: [Int] = []      // indices into bank
    @State private var checked = false
    @State private var firstCheck = true
    @State private var hints = false
    @State private var hintsUsed = 0
    @State private var score = 0

    private var total: Int { activity.items.count }
    private var done: Bool { index >= total }
    private var item: BuildSentenceActivity.Item { activity.items[min(index, total - 1)] }
    private var words: [String] { chosen.map { bank[$0] } }
    private var status: [Bool] { words.enumerated().map { k, w in k < item.answer.count && w == item.answer[k] } }
    private var full: Bool { words.count == item.answer.count }
    private var allRight: Bool { checked && full && status.allSatisfy { $0 } }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            ActivityHeader(progress: Double(index) / Double(total), counter: "\(min(index + 1, total))/\(total)") { controls?.close() }
            if done {
                finish
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    Eyebrow("Xếp câu · Build it", color: Palette.greenText)
                    Text("“\(item.en)”").font(.vavy(24, .heavy)).fixedSize(horizontal: false, vertical: true)
                    Text("Careful: some tiles differ only by their tone mark.").font(.vavy(14)).foregroundStyle(Palette.muted)
                }
                answerArea
                bankArea
                Spacer(minLength: 0)
                if checked { feedback }
                actions
            }
        }
        .padding(.horizontal, 20).padding(.top, 8).padding(.bottom, 20)
        .onAppear(perform: loadItem)
        .sensoryFeedback(trigger: checked) { _, new in new ? (allRight ? .success : .error) : nil }
    }

    private var answerArea: some View {
        FlowLayout(spacing: 8) {
            ForEach(Array(chosen.enumerated()), id: \.offset) { k, bankIndex in
                let ok = status[k]
                Button {
                    if !checked { chosen.remove(at: k) }
                } label: {
                    Text(bank[bankIndex]).font(.vavy(20, .heavy))
                        .padding(.horizontal, 14).frame(minHeight: 48)
                        .foregroundStyle(checked ? (ok ? Palette.greenInk : Palette.clayInk) : Palette.ink)
                        .background(checked ? (ok ? Palette.mint : Palette.blush) : Palette.surfaceSunken, in: .rect(cornerRadius: 12))
                        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(checked ? (ok ? Palette.green : Palette.clay) : Palette.surfaceSunken, lineWidth: 2))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Remove \(bank[bankIndex])")
            }
            if chosen.isEmpty {
                Text("Tap words below in the right order.").font(.vavy(14)).foregroundStyle(Palette.muted).padding(.vertical, 12)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, minHeight: 128, alignment: .topLeading)
        .card(radius: 20)
        .accessibilityLabel("Your sentence")
    }

    private var bankArea: some View {
        FlowLayout(spacing: 8, alignment: .center) {
            ForEach(Array(bank.enumerated()), id: \.offset) { i, word in
                let used = chosen.contains(i)
                Button {
                    if !used && !checked && chosen.count < item.answer.count { chosen.append(i) }
                } label: {
                    VStack(spacing: 0) {
                        Text(word).font(.vavy(20, .heavy))
                        if hints, let gloss = gloss(word) {
                            Text(gloss).font(.vavy(10, .semibold)).foregroundStyle(Palette.muted)
                        }
                    }
                    .padding(.horizontal, 14).padding(.vertical, 4)
                    .frame(minWidth: 52, minHeight: 52)
                    .foregroundStyle(used ? Palette.dashed : Palette.ink)
                    .background {
                        RoundedRectangle(cornerRadius: 12)
                            .fill(used ? Palette.locked : Palette.surface)
                            .shadow(color: used ? .clear : Palette.lineStrong, radius: 0, y: 2)
                    }
                    .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(used ? Palette.locked : Palette.lineStrong, lineWidth: 1.5))
                }
                .buttonStyle(.plain)
                .disabled(used)
                .accessibilityLabel(word + (hints ? ", \(gloss(word) ?? "")" : ""))
            }
        }
        .frame(maxWidth: .infinity)
        .accessibilityLabel("Word bank")
    }

    private var notes: [(got: String, need: String)] {
        guard checked else { return [] }
        return words.enumerated().compactMap { k, w in
            guard k < item.answer.count, w != item.answer[k], gloss(w) != nil,
                  w.lowercased() != item.answer[k].lowercased() else { return nil }
            return (w, item.answer[k])
        }
    }

    private var feedback: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(allRight ? "Đạt · Every tone mark is right" : (notes.isEmpty ? "Chưa đạt · Check the word order" : "Chưa đạt · A tone twin slipped in"))
                .font(.vavy(18, .heavy)).foregroundStyle(allRight ? Palette.greenInk : Palette.clayText)
            ForEach(notes, id: \.got) { note in
                Text("\(Text(note.got).bold()) means “\(gloss(note.got) ?? "")”. You need \(Text(note.need).bold()) (“\(gloss(note.need) ?? "")”).")
                    .font(.vavy(14))
            }
            if allRight { Text(item.vi).font(.vavy(16, .bold)) }
        }
        .padding(.horizontal, 16).padding(.vertical, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(allRight ? Palette.mint : Palette.blush, in: .rect(cornerRadius: 18))
    }

    private var actions: some View {
        HStack(spacing: 10) {
            if !hints && !allRight {
                Button("Gợi ý") { hints = true; hintsUsed += 1 }
                    .buttonStyle(SecondaryButtonStyle(foreground: Palette.mutedStrong, height: 54))
                    .frame(width: 96)
            }
            if !checked {
                Button("Kiểm tra · Check", action: check).buttonStyle(.primary).disabled(!full)
            } else if !allRight {
                Button("Sửa lại · Fix it", action: retry).buttonStyle(.primary(Palette.clay))
            } else {
                SpeakButton(text: item.vi, size: 54, fill: Palette.surface, label: "Listen")
                Button("Tiếp · Next", action: next).buttonStyle(.primary)
            }
        }
    }

    private var finish: some View {
        FinishView(symbol: "", big: "\(score)/\(total)", title: "Câu hay lắm!",
                   message: "Sentences right on the first check: \(score) of \(total). Hints used: \(hintsUsed).") {
            Button("Chơi lại · Play again", action: restart).buttonStyle(.primary)
            Button("Now say them: Hội thoại →") {
                controls?.close()
                router.tab = .conversation
            }
            .font(.vavy(15, .bold)).foregroundStyle(Palette.greenText).frame(minHeight: 44)
        }
    }

    private func gloss(_ word: String) -> String? {
        if let hit = glossary[word] { return hit }
        let key = Syllables.normalize(word)
        return glossary.first { Syllables.normalize($0.key) == key }?.value
    }

    private func loadItem() {
        guard !done else { return }
        // Deterministic shuffle per item so the bank doesn't jump around on re-render.
        var generator = SeededGenerator(seed: UInt64(truncatingIfNeeded: item.vi.hashValue))
        bank = (item.answer + item.distractors).shuffled(using: &generator)
        chosen = []
        checked = false
        firstCheck = true
        hints = false
    }

    private func check() {
        guard full else { return }
        let ok = words == item.answer
        if ok && firstCheck { score += 1 }
        firstCheck = false
        withAnimation(.snappy) { checked = true }
        if ok { speaker.speak(item.vi) }
    }

    private func retry() {
        // Keep the correct prefix, drop everything from the first mistake.
        if let firstWrong = status.firstIndex(of: false) { chosen = Array(chosen.prefix(firstWrong)) }
        checked = false
    }

    private func next() {
        index += 1
        if done { controls?.finish(score, total, score * 2) } else { loadItem() }
    }

    private func restart() {
        index = 0; score = 0; hintsUsed = 0
        loadItem()
    }
}

/// Small deterministic RNG (SplitMix64).
struct SeededGenerator: RandomNumberGenerator {
    private var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}
