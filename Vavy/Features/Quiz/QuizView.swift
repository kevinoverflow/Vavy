import SwiftUI

struct QuizView: View {
    var activity: QuizActivity
    @Environment(\.activityControls) private var controls
    @Environment(Speaker.self) private var speaker
    @Environment(LLMService.self) private var llm

    @State private var index = 0
    @State private var picked: Int?
    @State private var checked = false
    @State private var score = 0
    @State private var done = false
    @State private var tutor: TutorRequest?

    private var total: Int { activity.questions.count }
    private var question: QuizActivity.Question { activity.questions[min(index, total - 1)] }
    private var isRight: Bool { checked && picked == question.answer }

    var body: some View {
        VStack(spacing: 0) {
            ActivityHeader(progress: Double(done ? total : index + (checked ? 1 : 0)) / Double(total),
                           counter: "\(done ? total : index + 1)/\(total)") { controls?.close() }
                .padding(.horizontal, 20).padding(.top, 8).padding(.bottom, 8)

            if done {
                finish
            } else {
                ScrollView {
                    questionBody.padding(.horizontal, 20).padding(.top, 16)
                }
                bottomPanel
            }
        }
        .sheet(item: $tutor) { TutorSheet(request: $0) }
        .sensoryFeedback(trigger: checked) { _, new in new ? (isRight ? .success : .error) : nil }
    }

    private var questionBody: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text(question.ask.combined).font(.vavy(14, .semibold)).foregroundStyle(Palette.muted)
            HStack(spacing: 14) {
                if let audio = question.audio {
                    SpeakButton(text: audio, size: 52, fill: Palette.green, foreground: .white, label: "Play pronunciation")
                        .clipShape(.rect(cornerRadius: 16))
                }
                Text(question.prompt).font(.vavy(30, .heavy)).fixedSize(horizontal: false, vertical: true)
            }
            VStack(spacing: 10) {
                ForEach(Array(question.options.enumerated()), id: \.offset) { k, label in
                    option(k, label)
                }
            }
        }
    }

    private func option(_ k: Int, _ label: String) -> some View {
        var bg = Palette.surface, border = Palette.line, mark = "", markColor = Palette.greenText
        if !checked && k == picked { bg = Palette.mint; border = Palette.green }
        if checked && k == question.answer { bg = Palette.mint; border = Palette.green; mark = "✓" }
        if checked && k == picked && k != question.answer { bg = Palette.blush; border = Palette.clay; mark = "✕"; markColor = Palette.clay }
        let key = ["A", "B", "C", "D", "E", "F"][min(k, 5)]
        return Button { if !checked { picked = k } } label: {
            HStack(spacing: 14) {
                Text(key).font(.vavy(13, .bold)).foregroundStyle(Palette.mutedStrong)
                    .frame(width: 30, height: 30)
                    .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(border, lineWidth: 1.5))
                Text(label).font(.vavy(17, .semibold)).frame(maxWidth: .infinity, alignment: .leading)
                Text(mark).font(.vavy(18, .heavy)).foregroundStyle(markColor)
            }
            .foregroundStyle(Palette.ink)
            .padding(.horizontal, 16).frame(minHeight: 60)
            .background(bg, in: .rect(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(border, lineWidth: 2))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(key): \(label)")
        .accessibilityAddTraits(k == picked ? .isSelected : [])
    }

    @ViewBuilder private var bottomPanel: some View {
        if checked {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    FeedbackMark(correct: isRight)
                    Text(isRight ? "Đúng rồi!" : "Gần đúng rồi…").font(.vavy(20, .heavy))
                        .foregroundStyle(isRight ? Palette.greenInk : Palette.clayText)
                    Spacer()
                    if llm.client != nil {
                        Button {
                            tutor = TutorRequest(title: question.prompt, messages: TutorPrompts.askWhy(
                                "Why is “\(question.options[question.answer])” correct\(picked.map { $0 != question.answer ? " and “\(question.options[$0])” wrong" : "" } ?? "")?",
                                context: "Question: \(question.ask.en): \(question.prompt)\nOptions: \(question.options.joined(separator: ", "))\nNote: \(question.note ?? "")"))
                        } label: {
                            Label("Hỏi AI", systemImage: "sparkles").font(.vavy(14, .bold))
                        }
                        .tint(isRight ? Palette.greenInk : Palette.clayText)
                    }
                }
                if let note = question.note { Text(note).font(.vavy(15)).lineSpacing(3) }
                Button("Tiếp tục · Continue", action: next)
                    .buttonStyle(.primary(isRight ? Palette.greenDeep : Palette.clayDeep))
            }
            .padding(.horizontal, 20).padding(.top, 20).padding(.bottom, 16)
            .background(isRight ? Palette.mint : Palette.blush, in: UnevenRoundedRectangle(topLeadingRadius: 24, topTrailingRadius: 24))
            .transition(.move(edge: .bottom))
        } else {
            Button("Kiểm tra · Check", action: check)
                .buttonStyle(.primary)
                .disabled(picked == nil)
                .padding(.horizontal, 20).padding(.vertical, 16)
        }
    }

    private var finish: some View {
        FinishView(symbol: "trophy", big: nil, title: "Giỏi lắm!", message: "Well done. You got \(score) of \(total) right.") {
            HStack(spacing: 10) {
                StatTile(label: "Điểm XP", value: "+\(score * 2)", color: Palette.greenText)
                StatTile(label: "Chính xác", value: "\(Int((Double(score) / Double(total) * 100).rounded()))%", color: Palette.clayText)
            }
            Button("Về trang chủ · Home") { controls?.close() }.buttonStyle(.primary)
            Button("Làm lại · Try again") { restart() }
                .font(.vavy(15, .bold)).foregroundStyle(Palette.greenText).frame(minHeight: 44)
        }
    }

    private func check() {
        guard let picked else { return }
        withAnimation(.snappy) { checked = true }
        if picked == question.answer { score += 1 }
        if let audio = question.audio { speaker.speak(audio) }
    }

    private func next() {
        if index + 1 >= total {
            done = true
            controls?.finish(score, total, score * 2)
        } else {
            withAnimation(.snappy) {
                index += 1; picked = nil; checked = false
            }
        }
    }

    private func restart() {
        index = 0; picked = nil; checked = false; score = 0; done = false
    }
}

struct StatTile: View {
    var label: String
    var value: String
    var color: Color
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Eyebrow(label)
            Text(value).font(.vavy(26, .heavy)).foregroundStyle(color)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .card(radius: 16)
    }
}
