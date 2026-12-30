import SwiftUI
import Translation

/// Looks a word up in the lesson glossary, the iOS dictionary, Apple Translate and the AI tutor.
struct WordLookupSheet: View {
    var request: LookupRequest

    @Environment(ContentStore.self) private var content
    @Environment(ProgressStore.self) private var progress
    @Environment(LLMService.self) private var llm
    @Environment(AppSettings.self) private var settings
    @Environment(\.dismiss) private var dismiss

    @State private var showDictionary = false
    @State private var showTranslation = false
    @State private var explanation = ""
    @State private var explaining = false
    @State private var aiError: String?

    private var word: String { request.word.trimmingCharacters(in: .punctuationCharacters.union(.whitespaces)) }
    private var gloss: String? { request.gloss ?? LearningPath(content: content, progress: progress).gloss(for: word) }
    private var hasSystemDefinition: Bool { SystemDictionary.hasDefinition(word) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    headword
                    if let gloss {
                        section("Từ điển bài học · Lesson glossary") {
                            Text(gloss).font(.vavy(17, .semibold))
                        }
                    }
                    if let context = request.context, context != word {
                        section("Trong câu · In context") {
                            Text(context).font(.vavy(15)).foregroundStyle(Palette.mutedStrong)
                        }
                    }
                    sourcesRow
                    aiSection
                }
                .padding(20)
            }
            .pageBackground()
            .navigationTitle("Tra từ")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Xong") { dismiss() } } }
            .sheet(isPresented: $showDictionary) {
                ReferenceLibraryView(term: word).ignoresSafeArea()
            }
            .translationPresentation(isPresented: $showTranslation, text: request.context ?? word)
        }
    }

    private var headword: some View {
        HStack(alignment: .center, spacing: 14) {
            VStack(alignment: .leading, spacing: 8) {
                Text(word).font(.vavy(40, .heavy)).foregroundStyle(Palette.greenText)
                    .textSelection(.enabled)
                HStack(spacing: 6) {
                    ForEach(Array(Syllables.split(word).enumerated()), id: \.offset) { _, s in
                        SyllableToneChip(text: s, tone: Tone.of(s))
                    }
                }
            }
            Spacer()
            SpeakButton(text: word, size: 56, fill: Palette.green, foreground: .white)
        }
    }

    private var sourcesRow: some View {
        HStack(spacing: 10) {
            Button { showDictionary = true } label: {
                VStack(spacing: 4) {
                    Image(systemName: "character.book.closed.fill").font(.system(size: 20))
                    Text("Từ điển iOS").font(.vavy(13, .bold))
                    Text(hasSystemDefinition ? "Definition found" : "Add a dictionary")
                        .font(.vavy(11)).foregroundStyle(Palette.muted)
                }
                .frame(maxWidth: .infinity, minHeight: 84)
                .foregroundStyle(Palette.greenText)
                .card(radius: 16)
            }
            .buttonStyle(.plain)
            .accessibilityHint(hasSystemDefinition ? "Opens the system dictionary" : "Opens the system dictionary, where you can download a Vietnamese dictionary")

            Button { showTranslation = true } label: {
                VStack(spacing: 4) {
                    Image(systemName: "translate").font(.system(size: 20))
                    Text("Dịch · Translate").font(.vavy(13, .bold))
                    Text("Apple Translate").font(.vavy(11)).foregroundStyle(Palette.muted)
                }
                .frame(maxWidth: .infinity, minHeight: 84)
                .foregroundStyle(Palette.greenText)
                .card(radius: 16)
            }
            .buttonStyle(.plain)
        }
    }

    @ViewBuilder private var aiSection: some View {
        section("Giải thích · AI tutor") {
            if !explanation.isEmpty {
                TutorText(text: explanation)
            }
            if let aiError {
                Text(aiError).font(.vavy(13)).foregroundStyle(Palette.clayText)
            }
            if explaining && explanation.isEmpty { ProgressView() }
            if explanation.isEmpty && !explaining {
                if llm.client == nil {
                    Text("Turn on an AI provider in Settings › AI to get explanations, examples and dialect notes.")
                        .font(.vavy(13)).foregroundStyle(Palette.muted)
                } else {
                    Button { Task { await explain() } } label: {
                        Label("Giải thích bằng AI", systemImage: "sparkles")
                    }
                    .buttonStyle(PrimaryButtonStyle(height: 48))
                }
            }
        }
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Eyebrow(title)
            content()
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(radius: 16)
    }

    private func explain() async {
        explaining = true
        aiError = nil
        do {
            let messages = TutorPrompts.explainWord(word, context: request.context, gloss: gloss, dialect: settings.dialect)
            for try await delta in try llm.stream(messages, temperature: 0.3) { explanation += delta }
        } catch {
            aiError = error.localizedDescription
        }
        explaining = false
    }
}
