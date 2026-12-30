import SwiftUI

/// Syllable chips colored by verdict.
struct VerdictChips: View {
    var verdicts: [SyllableVerdict]
    var selected: Int?
    var select: (Int) -> Void

    var body: some View {
        FlowLayout(spacing: 6) {
            ForEach(verdicts) { v in
                Button { select(v.id) } label: {
                    VStack(spacing: 1) {
                        Text(v.expected).font(.vavy(18, .heavy))
                        Text(label(v)).font(.vavy(10, .bold)).foregroundStyle(v.isCorrect ? Palette.greenInk : Palette.clayInk)
                    }
                    .padding(.horizontal, 8).padding(.vertical, 5)
                    .frame(minWidth: 44, minHeight: 44)
                    .background(v.isCorrect ? Palette.mint : Palette.blush, in: .rect(cornerRadius: 12))
                    .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(selected == v.id ? Palette.ink : .clear, lineWidth: 2))
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(v.expected): \(label(v))")
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected == v.id ? .isSelected : [])
            }
        }
    }

    private func label(_ v: SyllableVerdict) -> String {
        switch v.status {
        case .correct: "✓ \(v.expectedTone.name)"
        case .wrongTone(_, let heardTone): "✕ \(heardTone.name)"
        case .wrongWord: "✕ word"
        case .missing: "✕ missed"
        }
    }
}

/// Expected contour (dashed) against the learner's measured contour.
struct ContourComparison: View {
    var expected: Tone
    var expectedWord: String
    var heardWord: String?
    var actual: [Double?]?
    var dialect: Dialect
    @State private var measured: [Double?]?

    private var reference: [Double?] { measured ?? expected.guide(in: dialect) }
    private var gain: Double {
        let peak = (reference + (actual ?? [])).compactMap { $0.map(abs) }.max() ?? 1
        return min(1.5, 26 / (4.5 * max(1, peak)))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 12) {
                HStack(spacing: 4) {
                    Rectangle().fill(Palette.ink).frame(width: 14, height: 2)
                    Text("\(measured == nil ? "Guide" : "Recording") · \(expectedWord)")
                }
                if actual?.contains(where: { $0 != nil }) == true {
                    HStack(spacing: 4) {
                        Capsule().fill(Palette.coral).frame(width: 14, height: 3)
                        Text("You · \(heardWord ?? expectedWord)")
                    }
                }
            }
            .font(.vavy(11, .semibold)).foregroundStyle(Palette.mutedStrong)
            ZStack {
                Rectangle().fill(Palette.lineStrong).frame(height: 1)
                ContourView(values: reference, color: Palette.ink, lineWidth: 2, dashed: true, gain: gain)
                if let actual { ContourView(values: actual, color: Palette.coral, lineWidth: 3.5, gain: gain) }
            }
            .frame(height: 64)
        }
        .padding(.horizontal, 10).padding(.vertical, 8)
        .background(Palette.surfaceSunken, in: .rect(cornerRadius: 14))
        .accessibilityElement(children: .ignore)
        .task(id: dialect.rawValue + expectedWord) {
            measured = nil
            if let url = SpeechReference.find(expectedWord, dialect)?.url {
                let sample = await Task.detached { try? ToneSample.read(url) }.value
                if !Task.isCancelled { measured = sample?.contour }
            }
        }
        .accessibilityLabel("Expected \(expected.name) tone on \(expectedWord)")
    }
}

/// Plain-language explanation of the first problem in a result.
enum PronunciationFeedback {
    // Compare the written syllables. This is a listening prompt, not a phoneme diagnosis.
    static func spellingHint(expected: String, heard: String) -> String {
        func parts(_ text: String) -> (String, String, String)? {
            let word = Tone.stripTone(Syllables.normalize(text))
            let vowels = "aăâeêioôơuưy"
            guard let start = word.firstIndex(where: { vowels.contains($0) }),
                  let end = word.lastIndex(where: { vowels.contains($0) }) else { return nil }
            return (String(word[..<start]), String(word[start...end]), String(word[word.index(after: end)...]))
        }
        if let a = parts(expected), let b = parts(heard) {
            if a.0 != b.0 && !a.0.isEmpty { return "Listen for the opening sound in “\(expected)” (\(a.0))." }
            if a.1 != b.1 { return "Compare the vowels “\(a.1)” and “\(b.1)”. Try “\(expected)” again." }
            if a.2 != b.2 && !a.2.isEmpty { return "Listen closely to the ending “\(a.2)” in “\(expected)”." }
        }
        return "Listen to the example again and repeat the syllable slowly."
    }

    static func explain(_ v: SyllableVerdict, dialect: Dialect) -> (body: String, fix: String) {
        let tone = v.expectedTone
        switch v.status {
        case .correct:
            return ("", "")
        case .wrongTone(let heard, let heardTone):
            return ("Expected \(v.expected) with \(tone.name) tone. The word was recognized, but it sounded like \(heard) (\(heardTone.name)).",
                    tone.spoken(in: dialect).fixTip)
        case .wrongWord(let heard):
            return ("Expected \(v.expected), but it sounded like “\(heard)”.",
                    spellingHint(expected: v.expected, heard: heard))
        case .missing:
            return ("“\(v.expected)” was not heard.", "Say the whole line without pausing, a little slower and louder.")
        }
    }
}

/// The dark listening panel with live pitch and a stop button.
struct ListeningPanel: View {
    var text: String?
    @Environment(PronunciationRecorder.self) private var recorder
    var partial: String
    var trace: [Double?]
    var stop: () -> Void

    var body: some View {
        VStack(spacing: 12) {
            Text("● Đang nghe · Listening").font(.vavy(12, .bold)).tracking(0.4).foregroundStyle(Palette.clayText)
            if let text { Text(text).font(.vavy(20, .heavy)).multilineTextAlignment(.center) }
            LivePitchTrace(trace: trace)
                .frame(height: 80)
                .padding(.horizontal, 12).padding(.vertical, 10)
                .background(Palette.night, in: .rect(cornerRadius: 16))
            Text(partial.isEmpty ? "Live pitch, shown in semitones. It is a guide only and does not decide the result." : "“\(partial)”")
                .font(.vavy(12)).foregroundStyle(Palette.muted).multilineTextAlignment(.center)
            if recorder.phase == .processing {
                ProgressView("Checking speech…")
            } else {
                RecordButton(isRecording: true, action: stop)
            }
        }
    }
}
