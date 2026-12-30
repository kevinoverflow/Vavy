import SwiftUI

/// Saved feedback, newest first, with share and delete.
struct FeedbackListView: View {
    @Environment(FeedbackCenter.self) private var center

    var body: some View {
        List {
            if center.items.isEmpty {
                ContentUnavailableView("No feedback yet", systemImage: "iphone.gen3.radiowaves.left.and.right",
                                       description: Text("Shake your iPhone on any screen to capture it, draw on it and add a note."))
            }
            ForEach(center.items) { item in
                HStack(spacing: 12) {
                    if let image = UIImage(contentsOfFile: item.annotatedURL.path) {
                        Image(uiImage: image).resizable().scaledToFit()
                            .frame(width: 44, height: 80)
                            .clipShape(.rect(cornerRadius: 6))
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        Label(item.category.label, systemImage: item.category.symbol).font(.subheadline.bold())
                        Text(item.note.isEmpty ? "No note" : item.note).font(.footnote).lineLimit(3)
                            .foregroundStyle(item.note.isEmpty ? Palette.muted : Palette.ink)
                        Text(item.date.formatted(date: .abbreviated, time: .shortened)).font(.caption).foregroundStyle(Palette.muted)
                    }
                    Spacer(minLength: 0)
                    ShareLink(items: [item.annotatedURL, item.markdownURL]) {
                        Image(systemName: "square.and.arrow.up")
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("Share feedback")
                }
                .swipeActions {
                    Button("Delete", role: .destructive) { center.delete(item) }
                }
            }
        }
        .navigationTitle("Phản hồi đã lưu")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { center.reload() }
    }
}
