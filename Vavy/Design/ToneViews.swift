import SwiftUI

/// Draws a pitch contour of 5 samples in semitones, matching the design's 100×60 grid
/// (x = 10 + 20i, y = 30 − 4.5·value). `nil` lifts the pen (glottal break).
struct ContourShape: Shape {
    var values: [Double?]
    /// Vertical exaggeration; reference contours span ±5 semitones, which reads flat in small boxes.
    var gain: Double = 1

    func path(in rect: CGRect) -> Path {
        var path = Path()
        guard !values.isEmpty else { return path }
        let step = 80.0 / Double(max(values.count - 1, 1))
        // Cap the exaggeration so the largest excursion still fits the box without clipping.
        let peak = values.compactMap { $0.map(abs) }.max() ?? 0
        let gain = peak > 0 ? min(self.gain, 26 / (4.5 * peak)) : self.gain
        var penDown = false
        for (i, value) in values.enumerated() {
            guard let value else { penDown = false; continue }
            let x = (10 + Double(i) * step) / 100 * rect.width
            let y = min(max(30 - value * 4.5 * gain, 2), 58) / 60 * rect.height
            let point = CGPoint(x: rect.minX + x, y: rect.minY + y)
            if penDown { path.addLine(to: point) } else { path.move(to: point) }
            penDown = true
        }
        return path
    }
}

struct ContourView: View {
    var values: [Double?]
    var color: Color = Palette.coral
    var lineWidth: CGFloat = 3
    var dashed = false
    var gain: Double = 1.5

    var body: some View {
        ContourShape(values: values, gain: gain)
            .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round, dash: dashed ? [5, 4] : []))
            .accessibilityHidden(true)
    }
}

/// A syllable with its tone contour underneath (used in conversation prompts).
struct SyllableToneChip: View {
    var text: String
    var tone: Tone
    var dialect: Dialect = .north
    var body: some View {
        VStack(spacing: 2) {
            Text(text).font(.vavy(20, .heavy))
            ContourView(values: tone.guide(in: dialect), lineWidth: 2.5).frame(width: 34, height: 14)
            Text(tone.name).font(.vavy(10, .semibold)).foregroundStyle(Palette.muted)
        }
        .padding(.horizontal, 8).padding(.top, 6).padding(.bottom, 4)
        .frame(minWidth: 44)
        .background(Palette.surfaceSunken, in: .rect(cornerRadius: 12))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(text), \(tone.name) tone")
    }
}

/// Scrolling live pitch trace drawn while recording.
struct LivePitchTrace: View {
    var trace: [Double?]
    var capacity = 120
    var color: Color = Palette.aqua

    var body: some View {
        Canvas { context, size in
            var path = Path()
            var penDown = false
            let dx = size.width / CGFloat(max(capacity - 1, 1))
            let offset = capacity - trace.count
            for (i, value) in trace.enumerated() {
                guard let value else { penDown = false; continue }
                let x = CGFloat(i + offset) * dx
                let y = size.height / 2 - CGFloat(min(max(value, -8), 8)) / 8 * (size.height / 2 - 3)
                let p = CGPoint(x: x, y: y)
                if penDown { path.addLine(to: p) } else { path.move(to: p) }
                penDown = true
            }
            var mid = Path()
            mid.move(to: CGPoint(x: 0, y: size.height / 2))
            mid.addLine(to: CGPoint(x: size.width, y: size.height / 2))
            context.stroke(mid, with: .color(Palette.mutedStrong.opacity(0.6)), style: StrokeStyle(lineWidth: 1, dash: [3, 4]))
            context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
        }
        .accessibilityLabel("Live pitch trace")
    }
}

/// Large green microphone button from the design.
struct RecordButton: View {
    var isRecording: Bool
    var size: CGFloat = 76
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                Circle().fill(isRecording ? Palette.clay : Palette.green)
                Circle().strokeBorder(isRecording ? Palette.blush : Palette.mint, lineWidth: size > 60 ? 5 : 4)
                if isRecording {
                    RoundedRectangle(cornerRadius: 5).fill(.white).frame(width: size * 0.3, height: size * 0.3)
                } else {
                    Image(systemName: "mic.fill").font(.system(size: size * 0.36, weight: .semibold)).foregroundStyle(.white)
                }
            }
            .frame(width: size, height: size)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(isRecording ? "Stop recording" : "Record")
        .sensoryFeedback(.impact, trigger: isRecording)
    }
}
