import PencilKit
import SwiftUI

/// Draw on a screenshot, add a note, and save it as feedback.
struct FeedbackEditorView: View {
    let screenshot: UIImage
    let context: [String: String]
    var onClose: () -> Void

    @Environment(FeedbackCenter.self) private var center

    private enum Tool: Hashable { case pen(Int), marker, eraser }
    private static let inks: [UIColor] = [.systemRed, .systemBlue, .black, .white]

    @State private var canvas = PKCanvasView()
    @State private var tool: Tool = .pen(0)
    @State private var category: FeedbackItem.Category = .bug
    @State private var note = ""
    @State private var saved: FeedbackItem?
    @State private var error: String?
    @FocusState private var noteFocused: Bool

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                if let saved {
                    savedView(saved)
                } else {
                    drawingArea
                    VStack(spacing: 12) {
                        toolbar
                        details
                    }
                    .contentShape(.rect)
                    // Swipe down below the screenshot to hide the keyboard; the canvas keeps its own drags.
                    .simultaneousGesture(DragGesture(minimumDistance: 20).onEnded { drag in
                        if drag.translation.height > 30 && abs(drag.translation.width) < drag.translation.height { noteFocused = false }
                    })
                }
            }
            .padding(.horizontal, 16).padding(.bottom, 12)
            .pageBackground()
            .navigationTitle("Phản hồi · Feedback")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(saved == nil ? "Huỷ" : "Xong", action: onClose)
                }
                if saved == nil {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Lưu", action: save).fontWeight(.bold)
                    }
                }
            }
        }
        .onChange(of: tool, initial: true) { applyTool() }
    }

    // MARK: Drawing

    private var drawingArea: some View {
        Image(uiImage: screenshot)
            .resizable()
            .scaledToFit()
            .overlay {
                // The canvas always works in screenshot points and is only scaled to fit, so strokes stay
                // on the image when the layout shrinks (e.g. while the keyboard is up).
                GeometryReader { geo in
                    CanvasRepresentable(canvas: canvas)
                        .frame(width: screenshot.size.width, height: screenshot.size.height)
                        .scaleEffect(geo.size.width / max(screenshot.size.width, 1), anchor: .topLeading)
                }
            }
            .clipShape(.rect(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Palette.lineStrong))
            .shadow(color: .black.opacity(0.12), radius: 8, y: 2)
            .frame(maxHeight: .infinity)
            .accessibilityLabel("Screenshot. Draw on it to mark what you mean.")
    }

    private var toolbar: some View {
        HStack(spacing: 10) {
            ForEach(Self.inks.indices, id: \.self) { i in
                Button { tool = .pen(i) } label: {
                    Circle().fill(Color(uiColor: Self.inks[i]))
                        .frame(width: 26, height: 26)
                        .overlay(Circle().strokeBorder(Palette.lineStrong))
                        .padding(3)
                        .overlay(Circle().strokeBorder(tool == .pen(i) ? Palette.green : .clear, lineWidth: 2.5))
                }
                .accessibilityLabel("Pen \(["red", "blue", "black", "white"][i])")
            }
            toolButton("highlighter", label: "Highlighter", isOn: tool == .marker) { tool = .marker }
            toolButton("eraser", label: "Eraser", isOn: tool == .eraser) { tool = .eraser }
            Spacer(minLength: 0)
            toolButton("arrow.uturn.backward", label: "Undo", isOn: false) { canvas.undoManager?.undo() }
            toolButton("trash", label: "Clear drawing", isOn: false) { canvas.drawing = PKDrawing() }
        }
        .buttonStyle(.plain)
    }

    private func toolButton(_ symbol: String, label: String, isOn: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 17, weight: .semibold))
                .frame(width: 36, height: 36)
                .foregroundStyle(isOn ? .white : Palette.mutedStrong)
                .background(isOn ? Palette.green : Palette.surface, in: .circle)
                .overlay(Circle().strokeBorder(Palette.line))
        }
        .accessibilityLabel(label)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private func applyTool() {
        switch tool {
        case .pen(let i): canvas.tool = PKInkingTool(.pen, color: Self.inks[i], width: 5)
        case .marker: canvas.tool = PKInkingTool(.marker, color: UIColor.systemYellow.withAlphaComponent(0.5), width: 22)
        case .eraser: canvas.tool = PKEraserTool(.vector)
        }
    }

    // MARK: Details

    private var details: some View {
        VStack(spacing: 10) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(FeedbackItem.Category.allCases) { c in
                        Button { category = c } label: {
                            Label(c.label, systemImage: c.symbol)
                                .font(.vavy(13, .bold))
                                .padding(.horizontal, 11).frame(minHeight: 36)
                                .foregroundStyle(category == c ? .white : Palette.mutedStrong)
                                .background(category == c ? Palette.green : Palette.surface, in: .capsule)
                                .overlay(Capsule().strokeBorder(category == c ? Palette.green : Palette.line))
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(category == c ? .isSelected : [])
                    }
                }
            }
            TextField("What should change? · Ghi chú", text: $note, axis: .vertical)
                .font(.vavy(15))
                .lineLimit(2...5)
                .focused($noteFocused)
                .padding(12)
                .padding(.trailing, noteFocused ? 36 : 0)
                .card(radius: 14)
                .overlay(alignment: .topTrailing) {
                    if noteFocused {
                        Button { noteFocused = false } label: {
                            Image(systemName: "keyboard.chevron.compact.down").font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(Palette.mutedStrong)
                                .frame(width: 44, height: 44)
                        }
                        .accessibilityLabel("Hide keyboard")
                    }
                }
            if let error {
                Text(error).font(.vavy(13)).foregroundStyle(Palette.clayText)
            }
        }
    }

    // MARK: Save

    private func save() {
        noteFocused = false
        do {
            saved = try center.save(screenshot: screenshot, annotated: composite(), category: category, note: note, context: context)
        } catch {
            self.error = "Could not save: \(error.localizedDescription)"
        }
    }

    /// Screenshot with the drawing burned in at full resolution.
    private func composite() -> UIImage {
        let size = screenshot.size
        guard !canvas.drawing.strokes.isEmpty else { return screenshot }
        let ink = canvas.drawing.image(from: CGRect(origin: .zero, size: size), scale: screenshot.scale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = screenshot.scale
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in
            screenshot.draw(in: CGRect(origin: .zero, size: size))
            ink.draw(in: CGRect(origin: .zero, size: size))
        }
    }

    private func savedView(_ item: FeedbackItem) -> some View {
        VStack(spacing: 16) {
            if let image = UIImage(contentsOfFile: item.annotatedURL.path) {
                Image(uiImage: image).resizable().scaledToFit()
                    .clipShape(.rect(cornerRadius: 14))
                    .frame(maxHeight: .infinity)
            }
            Label("Đã lưu · Saved to Files › Vavy › Feedback", systemImage: "checkmark.circle.fill")
                .font(.vavy(15, .bold)).foregroundStyle(Palette.greenInk)
            ShareLink(items: [item.annotatedURL, item.markdownURL]) {
                Label("Chia sẻ · Share", systemImage: "square.and.arrow.up")
            }
            .buttonStyle(.primary)
        }
    }
}

/// PKCanvasView configured for finger drawing on a transparent background.
private struct CanvasRepresentable: UIViewRepresentable {
    let canvas: PKCanvasView

    func makeUIView(context: Context) -> PKCanvasView {
        canvas.backgroundColor = .clear
        canvas.isOpaque = false
        canvas.drawingPolicy = .anyInput
        canvas.isScrollEnabled = false
        canvas.overrideUserInterfaceStyle = .light // keep ink colors as chosen
        return canvas
    }

    func updateUIView(_ uiView: PKCanvasView, context: Context) {}
}
