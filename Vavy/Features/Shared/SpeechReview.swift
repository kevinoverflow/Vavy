import SwiftUI

struct SpeechReview: View {
    let result: PronunciationResult
    let expected: String
    @Environment(PronunciationRecorder.self) private var recorder
    @Environment(Speaker.self) private var speaker

    @State private var selected: Int?
    private var focus: SyllableVerdict? { result.verdicts.first { $0.id == selected } ?? result.focus }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let reason = result.uncertainty {
                Label("Chưa rõ · Try again", systemImage: "waveform.badge.magnifyingglass")
                    .font(.vavy(16, .bold))
                Text(reason + " This take won’t count.").font(.vavy(14))
            } else {
                Label(result.passed ? "Đạt · Speech matched" : "Luyện thêm · Try again",
                      systemImage: result.passed ? "checkmark.circle.fill" : "arrow.clockwise.circle.fill")
                    .font(.vavy(16, .bold)).foregroundStyle(result.passed ? Palette.greenText : Palette.clayText)
                if result.verdicts.count > 1 {
                    Text("Tap a syllable to review it.").font(.vavy(12)).foregroundStyle(Palette.muted)
                    VerdictChips(verdicts: result.verdicts, selected: focus?.id) { selected = $0 }
                }
                if let rhythm = result.rhythmTip { Text(rhythm).font(.vavy(14)) }
                if let v = focus {
                    if !v.isCorrect {
                        let explanation = PronunciationFeedback.explain(v, dialect: result.dialect)
                        Text(explanation.body).font(.vavy(14))
                        if v.advice?.tip == nil { Text(explanation.fix).font(.vavy(14, .semibold)) }
                    }
                    if let advice = v.advice {
                        if let tip = advice.tip {
                            Text("**\(v.expected)** · \(tip)").font(.vavy(14))
                        }
                        DisclosureGroup("Pitch & timing · \(v.expected)") {
                            ContourComparison(expected: v.expectedTone, expectedWord: v.expected, heardWord: v.recognizedWord,
                                              actual: v.contour, dialect: result.dialect)
                            VStack(alignment: .leading, spacing: 5) {
                                if let c = v.confidence {
                                    LabeledContent("Recognition confidence", value: "\(Int(c * 100))%")
                                }
                                LabeledContent("Pitch shape", value: "\(advice.shape)/100")
                                if let timing = advice.timing { LabeledContent("Duration", value: "\(timing)/100") }
                                if let fit = advice.modelFit { LabeledContent("Core ML tone match", value: "\(fit)/100") }
                                Text("Experimental estimates. Only speech recognition affects progress.")
                                    .foregroundStyle(Palette.muted)
                            }.font(.vavy(13))
                        }.font(.vavy(14, .bold)).tint(Palette.greenText)
                    }
                    if result.dialect == .south && [.hoi, .nga].contains(v.expectedTone) {
                        Text("In Southern speech, hỏi and ngã can sound alike. Keep the written mark in \(v.expected).")
                            .font(.vavy(13)).foregroundStyle(Palette.mutedStrong)
                    }
                    if result.verdicts.count > 1 {
                        Button("Listen to “\(v.expected)”") { speaker.reference(v.expected, dialect: result.dialect) }
                            .font(.vavy(14, .bold))
                    }
                }
            }
            HStack(spacing: 6) {
                play("Listen", "speaker.wave.2.fill") { speaker.reference(expected, dialect: result.dialect) }
                if let recording = recorder.replay {
                    play("My voice", "waveform") { speaker.replay(recording) }
                    play("Compare", "arrow.left.arrow.right") {
                        speaker.reference(expected, dialect: result.dialect, followedBy: recording)
                    }
                }
            }
            Text(SpeechReference.find(expected, result.dialect).map { "Reference · \($0.speaker) · \($0.dialect.shortLabel)" }
                 ?? "Reference · \(speaker.synthesizedLabel(expected, dialect: result.dialect))")
                .font(.vavy(11)).foregroundStyle(Palette.muted)
        }
        .padding(14).card(radius: 18)
    }

    private func play(_ label: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Image(systemName: symbol)
                Text(label).font(.vavy(12, .bold))
            }
            .foregroundStyle(Palette.greenInk)
            .frame(maxWidth: .infinity, minHeight: 52)
            .background(Palette.mint, in: .rect(cornerRadius: 12))
        }.buttonStyle(.plain)
    }
}
