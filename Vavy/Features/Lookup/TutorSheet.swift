import SwiftUI

struct TutorRequest: Identifiable {
    let id = UUID()
    var title: String
    var messages: [LLMMessage]
}

/// Streams an AI explanation and allows follow-up questions.
struct TutorSheet: View {
    var request: TutorRequest
    @Environment(LLMService.self) private var llm
    @Environment(\.dismiss) private var dismiss

    @State private var turns: [LLMMessage] = []
    @State private var streaming = ""
    @State private var isWorking = false
    @State private var error: String?
    @State private var followUp = ""

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(Array(turns.enumerated()), id: \.offset) { index, message in
                        if message.role == .assistant {
                            TutorText(text: message.content)
                        } else if message.role == .user, index >= request.messages.count {
                            Text(message.content).font(.vavy(15, .semibold)).foregroundStyle(Palette.greenText)
                                .padding(.top, 6)
                        }
                    }
                    if isWorking {
                        if streaming.isEmpty {
                            ProgressView().padding(.vertical, 8)
                        } else {
                            TutorText(text: streaming)
                        }
                    }
                    if let error {
                        Label(error, systemImage: "exclamationmark.triangle.fill").font(.vavy(14)).foregroundStyle(Palette.clayText)
                    }
                }
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .safeAreaInset(edge: .bottom) {
                HStack(spacing: 10) {
                    TextField("Ask a follow-up…", text: $followUp)
                        .font(.vavy(15))
                        .padding(.horizontal, 14).frame(minHeight: 44)
                        .card(radius: 22)
                        .submitLabel(.send)
                        .onSubmit(sendFollowUp)
                    Button(action: sendFollowUp) {
                        Image(systemName: "arrow.up").font(.system(size: 17, weight: .bold)).foregroundStyle(.white)
                            .frame(width: 44, height: 44).background(Palette.green, in: .circle)
                    }
                    .disabled(followUp.trimmingCharacters(in: .whitespaces).isEmpty || isWorking)
                    .accessibilityLabel("Send")
                }
                .padding(.horizontal, 16).padding(.vertical, 10)
                .background(.bar)
            }
            .pageBackground()
            .navigationTitle(request.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Xong") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
        .task {
            turns = request.messages
            await run()
        }
    }

    private func sendFollowUp() {
        let q = followUp.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty, !isWorking else { return }
        followUp = ""
        turns.append(.user(q))
        Task { await run() }
    }

    private func run() async {
        isWorking = true
        streaming = ""
        error = nil
        do {
            for try await delta in try llm.stream(turns) { streaming += delta }
            turns.append(.assistant(streaming.trimmingCharacters(in: .whitespacesAndNewlines)))
        } catch {
            self.error = error.localizedDescription
        }
        streaming = ""
        isWorking = false
    }
}

/// Renders model output with basic Markdown.
struct TutorText: View {
    var text: String
    var body: some View {
        Text(markdown).font(.vavy(15)).lineSpacing(3).textSelection(.enabled)
    }
    private var markdown: AttributedString {
        (try? AttributedString(markdown: text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
            ?? AttributedString(text)
    }
}
