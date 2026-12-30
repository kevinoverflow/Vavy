import SwiftUI

// MARK: - Buttons

struct PrimaryButtonStyle: ButtonStyle {
    var fill: Color = Palette.green
    var foreground: Color = .white
    var height: CGFloat = 54

    func makeBody(configuration: Configuration) -> some View {
        PrimaryButtonBody(configuration: configuration, fill: fill, foreground: foreground, height: height)
    }

    private struct PrimaryButtonBody: View {
        let configuration: Configuration
        let fill: Color, foreground: Color, height: CGFloat
        @Environment(\.isEnabled) private var isEnabled

        var body: some View {
            configuration.label
                .font(.vavy(17, .bold))
                .frame(maxWidth: .infinity, minHeight: height)
                .padding(.horizontal, 12)
                .foregroundStyle(isEnabled ? foreground : Palette.muted)
                .background(isEnabled ? fill : Palette.lineStrong, in: .rect(cornerRadius: 16))
                .opacity(configuration.isPressed ? 0.85 : 1)
                .scaleEffect(configuration.isPressed ? 0.98 : 1)
                .animation(.snappy(duration: 0.15), value: configuration.isPressed)
        }
    }
}

struct SecondaryButtonStyle: ButtonStyle {
    var foreground: Color = Palette.greenText
    var height: CGFloat = 52

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.vavy(15, .bold))
            .frame(maxWidth: .infinity, minHeight: height)
            .padding(.horizontal, 12)
            .foregroundStyle(foreground)
            .background(Palette.surface, in: .rect(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(Palette.lineStrong))
            .opacity(configuration.isPressed ? 0.8 : 1)
    }
}

extension ButtonStyle where Self == PrimaryButtonStyle {
    static var primary: PrimaryButtonStyle { PrimaryButtonStyle() }
    static func primary(_ fill: Color) -> PrimaryButtonStyle { PrimaryButtonStyle(fill: fill) }
}

extension ButtonStyle where Self == SecondaryButtonStyle {
    static var secondary: SecondaryButtonStyle { SecondaryButtonStyle() }
}

/// Round 44pt icon button used for back/close.
struct CircleIconButton: View {
    var systemName: String
    var label: String
    var filled = true
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 17, weight: .semibold))
                .frame(width: 44, height: 44)
                .foregroundStyle(filled ? Palette.ink : Palette.mutedStrong)
                .background(filled ? Palette.surface : .clear, in: .circle)
                .overlay(Circle().stroke(filled ? Palette.line : .clear))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

/// Plays Vietnamese text aloud.
struct SpeakButton: View {
    @Environment(Speaker.self) private var speaker
    var text: String
    var size: CGFloat = 44
    var fill: Color = Palette.mint
    var foreground: Color = Palette.greenText
    var label: String?
    var dialect: Dialect?

    var body: some View {
        Button {
            if let dialect { speaker.reference(text, dialect: dialect) }
            else { speaker.speak(text) }
        } label: {
            Image(systemName: speaker.current == text ? "speaker.wave.3.fill" : "speaker.wave.2.fill")
                .font(.system(size: size * 0.4, weight: .semibold))
                .symbolEffect(.variableColor.iterative, isActive: speaker.current == text)
                .frame(width: size, height: size)
                .foregroundStyle(foreground)
                .background(fill, in: .circle)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label ?? "Play \(text)")
    }
}

// MARK: - Surfaces

struct CardBackground: ViewModifier {
    var radius: CGFloat = 18
    var border: Color = Palette.line
    var lineWidth: CGFloat = 1
    var fill: Color = Palette.surface

    func body(content: Content) -> some View {
        content
            .background(fill, in: .rect(cornerRadius: radius))
            .overlay(RoundedRectangle(cornerRadius: radius).strokeBorder(border, lineWidth: lineWidth))
    }
}

extension View {
    func card(radius: CGFloat = 18, border: Color = Palette.line, lineWidth: CGFloat = 1, fill: Color = Palette.surface) -> some View {
        modifier(CardBackground(radius: radius, border: border, lineWidth: lineWidth, fill: fill))
    }

    /// The app's page background.
    func pageBackground() -> some View {
        background(Palette.background.ignoresSafeArea())
    }
}

struct ProgressBar: View {
    var value: Double
    var fill: Color = Palette.green
    var track: Color = Palette.line
    var height: CGFloat = 10

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(track)
                Capsule().fill(fill)
                    .frame(width: max(value > 0 ? height : 0, geo.size.width * min(max(value, 0), 1)))
            }
        }
        .frame(height: height)
        .animation(.smooth, value: value)
        .accessibilityElement()
        .accessibilityValue("\(Int(value * 100)) percent")
    }
}

struct Badge: View {
    var text: String
    var fill: Color = Palette.blush
    var foreground: Color = Palette.clayInk
    var body: some View {
        Text(text)
            .font(.vavy(11, .bold))
            .padding(.horizontal, 8).padding(.vertical, 3)
            .foregroundStyle(foreground)
            .background(fill, in: .capsule)
    }
}

/// The header row used by full-screen activities: close button, progress, counter.
struct ActivityHeader: View {
    var progress: Double
    var counter: String
    var fill: Color = Palette.green
    var close: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            CircleIconButton(systemName: "xmark", label: "Close", filled: false, action: close)
            ProgressBar(value: progress, fill: fill, height: 12)
            Text(counter)
                .font(.vavy(14, .bold))
                .foregroundStyle(Palette.muted)
                .monospacedDigit()
                .frame(minWidth: 34, alignment: .trailing)
        }
    }
}

/// Status pill shown after checking an answer.
struct FeedbackMark: View {
    var correct: Bool
    var size: CGFloat = 32
    var body: some View {
        Image(systemName: correct ? "checkmark" : "exclamationmark")
            .font(.system(size: size * 0.45, weight: .heavy))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(correct ? Palette.greenDeep : Palette.clayDeep, in: .circle)
            .accessibilityHidden(true)
    }
}

/// Celebratory finish screen shared by the exercises.
struct FinishView<Actions: View>: View {
    var symbol: String
    var big: String?
    var title: String
    var message: String
    var tint: Color = Palette.greenText
    @ViewBuilder var actions: Actions

    var body: some View {
        VStack(spacing: 16) {
            Spacer()
            if let big {
                Text(big).font(.vavy(56, .heavy)).foregroundStyle(tint)
            } else {
                Image(systemName: symbol)
                    .font(.system(size: 52, weight: .semibold))
                    .foregroundStyle(tint)
                    .frame(width: 116, height: 116)
                    .background(Palette.mint, in: .circle)
                    .symbolEffect(.bounce, value: title)
            }
            Text(title).font(.vavy(28, .heavy)).multilineTextAlignment(.center)
            Text(message).font(.vavy(15)).foregroundStyle(Palette.muted).multilineTextAlignment(.center)
            VStack(spacing: 10) { actions }.padding(.top, 6)
            Spacer()
        }
        .padding(24)
    }
}

// MARK: - Layout

/// Wraps children onto multiple lines.
struct FlowLayout: Layout {
    var spacing: CGFloat = 8
    var lineSpacing: CGFloat = 8
    var alignment: HorizontalAlignment = .leading

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = rows(for: subviews, width: proposal.width ?? .infinity)
        let height = rows.reduce(0) { $0 + $1.height } + CGFloat(max(rows.count - 1, 0)) * lineSpacing
        let width = rows.map(\.width).max() ?? 0
        return CGSize(width: proposal.width ?? width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in rows(for: subviews, width: bounds.width) {
            var x = switch alignment {
            case .center: bounds.minX + (bounds.width - row.width) / 2
            case .trailing: bounds.maxX - row.width
            default: bounds.minX
            }
            for index in row.indices {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(at: CGPoint(x: x, y: y + (row.height - size.height)), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += row.height + lineSpacing
        }
    }

    private struct Row { var indices: [Int] = []; var width: CGFloat = 0; var height: CGFloat = 0 }

    private func rows(for subviews: Subviews, width: CGFloat) -> [Row] {
        var rows: [Row] = [Row()]
        for (i, view) in subviews.enumerated() {
            let size = view.sizeThatFits(.unspecified)
            let needed = rows[rows.count - 1].indices.isEmpty ? size.width : rows[rows.count - 1].width + spacing + size.width
            if needed > width, !rows[rows.count - 1].indices.isEmpty {
                rows.append(Row())
            }
            var row = rows[rows.count - 1]
            row.width = row.indices.isEmpty ? size.width : row.width + spacing + size.width
            row.height = max(row.height, size.height)
            row.indices.append(i)
            rows[rows.count - 1] = row
        }
        return rows.filter { !$0.indices.isEmpty }
    }
}
