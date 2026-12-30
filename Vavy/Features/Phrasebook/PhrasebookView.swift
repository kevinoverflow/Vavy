import SwiftUI

/// Mẫu câu tab: every phrasebook in the content, grouped by unit.
struct PhrasebookListView: View {
    @Environment(ContentStore.self) private var content
    @Environment(ProgressStore.self) private var progress

    var body: some View {
        let books = LearningPath(content: content, progress: progress).phrasebooks()
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Mẫu câu").font(.vavy(30, .heavy)).tracking(-0.5)
                    Text("Phrasebook · tap a phrase to hear it").font(.vavy(14)).foregroundStyle(Palette.muted)
                }
                .padding(.bottom, 8)
                ForEach(books, id: \.1.id) { pack, book in
                    NavigationLink {
                        PhrasebookView(activity: book, packTitle: pack.title, packID: pack.id)
                    } label: {
                        let accent = Palette.accent(pack.accent)
                        HStack(spacing: 14) {
                            Image(systemName: pack.icon ?? "book.closed").font(.system(size: 20, weight: .semibold))
                                .foregroundStyle(accent.text)
                                .frame(width: 44, height: 44).background(accent.soft, in: .rect(cornerRadius: 12))
                            VStack(alignment: .leading, spacing: 2) {
                                Text("\(pack.order) · \(pack.title.vi)").font(.vavy(16, .bold))
                                Text("\(pack.title.en) · \(book.phrases.count) phrases").font(.vavy(13)).foregroundStyle(Palette.muted)
                            }
                            Spacer()
                            Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.muted)
                        }
                        .padding(.horizontal, 14).padding(.vertical, 12)
                        .card(radius: 16)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(20)
        }
        .pageBackground()
        .toolbar(.hidden, for: .navigationBar)
    }
}

struct PhrasebookView: View {
    var activity: PhrasebookActivity
    var packTitle: Bilingual
    var packID: String?

    @Environment(\.activityControls) private var controls
    @Environment(AppSettings.self) private var settings
    @Environment(AppRouter.self) private var router
    @Environment(Speaker.self) private var speaker
    @Environment(ProgressStore.self) private var progress
    @Environment(LLMService.self) private var llm

    @State private var dialect: Dialect?
    @State private var open: Int? = 1
    @State private var tutor: TutorRequest?

    private var currentDialect: Dialect { dialect ?? settings.dialect }
    private let headerFill = Palette.clay
    private let headerDeep = Palette.clayDeep

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                header
                VStack(spacing: 10) {
                    ForEach(Array(activity.phrases.enumerated()), id: \.offset) { i, phrase in
                        phraseCard(i, phrase)
                    }
                    if controls != nil || packID != nil {
                        Button(isComplete ? "Đã học · Learned" : "Đã học xong · Mark as learned", action: markLearned)
                            .buttonStyle(.primary)
                            .disabled(isComplete && controls == nil)
                            .padding(.top, 8)
                    }
                }
                .padding(.horizontal, 20).padding(.top, 18).padding(.bottom, 28)
            }
        }
        .ignoresSafeArea(edges: .top)
        .pageBackground()
        .toolbarBackground(.hidden, for: .navigationBar)
        .toolbar {
            if let controls {
                ToolbarItem(placement: .topBarLeading) {
                    Button { controls.close() } label: { Image(systemName: "xmark") }
                        .accessibilityLabel("Close")
                }
            }
        }
        .sheet(item: $tutor) { TutorSheet(request: $0) }
    }

    private var isComplete: Bool {
        guard let packID else { return false }
        return progress.completedActivityIDs(in: packID).contains(activity.id)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 16) {
            Eyebrow(activity.title?.vi ?? "Mẫu câu", color: Palette.blushText)
            VStack(alignment: .leading, spacing: 4) {
                Text(packTitle.vi).font(.vavy(30, .heavy)).tracking(-0.5)
                Text(packTitle.en).font(.vavy(15)).foregroundStyle(Palette.blushText)
            }
            HStack(spacing: 4) {
                ForEach(Dialect.allCases) { d in
                    Button { dialect = d } label: {
                        Text(d.label).font(.vavy(15, .bold))
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .foregroundStyle(currentDialect == d ? headerDeep : .white)
                            .background(currentDialect == d ? Color.white : .clear, in: .rect(cornerRadius: 11))
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(currentDialect == d ? .isSelected : [])
                }
            }
            .padding(4)
            .background(headerDeep, in: .rect(cornerRadius: 14))
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 20)
        .padding(.top, 108)
        .padding(.bottom, 22)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(headerFill, in: UnevenRoundedRectangle(bottomLeadingRadius: 28, bottomTrailingRadius: 28))
    }

    private func phraseCard(_ i: Int, _ phrase: PhrasebookActivity.Phrase) -> some View {
        let isOpen = open == i
        let text = phrase.text(for: currentDialect)
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Button { withAnimation(.snappy) { open = isOpen ? nil : i } } label: {
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 8) {
                            Text(text).font(.vavy(17, .bold)).multilineTextAlignment(.leading)
                            if phrase.differs { Badge(text: "Bắc ≠ Nam") }
                        }
                        Text(phrase.en).font(.vavy(14)).foregroundStyle(Palette.muted).multilineTextAlignment(.leading)
                    }
                    .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
                    .padding(.leading, 16).padding(.vertical, 6)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityHint(isOpen ? "Collapses the word-by-word gloss" : "Shows the word-by-word gloss")
                SpeakButton(text: text, label: "Play \(text)", dialect: currentDialect)
            }
            .padding(.vertical, 8).padding(.trailing, 8)

            if isOpen {
                VStack(alignment: .leading, spacing: 10) {
                    Eyebrow("Từng chữ · Word by word")
                    FlowLayout(spacing: 8) {
                        ForEach(Array(phrase.glosses(for: currentDialect).enumerated()), id: \.offset) { _, word in
                            Button { router.lookUp(word.vi, context: text, gloss: word.en) } label: {
                                VStack(alignment: .leading, spacing: 0) {
                                    Text(word.vi).font(.vavy(15, .bold)).foregroundStyle(Palette.greenText)
                                    Text(word.en).font(.vavy(12)).foregroundStyle(Palette.mutedStrong)
                                }
                                .padding(.horizontal, 10).padding(.vertical, 6)
                                .background(Palette.surfaceSunken, in: .rect(cornerRadius: 10))
                            }
                            .buttonStyle(.plain)
                            .accessibilityHint("Look up \(word.vi)")
                        }
                    }
                    if phrase.differs {
                        let other: Dialect = currentDialect == .north ? .south : .north
                        Text("\(other == .south ? "Trong Nam · In the South" : "Ngoài Bắc · In the North"): \(Text(phrase.text(for: other)).bold())")
                            .font(.vavy(13)).foregroundStyle(Palette.mutedStrong)
                    }
                    if llm.client != nil {
                        Button {
                            tutor = TutorRequest(title: text, messages: TutorPrompts.askWhy(
                                "Break this phrase down: word order, politeness and when to use it.",
                                context: "Phrase (\(currentDialect.shortLabel)): \(text) = \(phrase.en)"))
                        } label: {
                            Label("Giải thích · Explain", systemImage: "sparkles").font(.vavy(13, .bold))
                        }
                        .tint(Palette.greenText)
                    }
                }
                .padding(.horizontal, 16).padding(.top, 12).padding(.bottom, 14)
                .overlay(alignment: .top) { Rectangle().fill(Palette.line).frame(height: 1) }
            }
        }
        .card(radius: 18, border: isOpen ? Palette.green : Palette.line)
    }

    private func markLearned() {
        if let controls {
            controls.finish(activity.phrases.count, activity.phrases.count, 3)
            controls.close()
        } else if let packID, !isComplete {
            progress.recordCompletion(pack: packID, activity: activity.id, score: activity.phrases.count, total: activity.phrases.count, xp: 3)
        }
    }
}
