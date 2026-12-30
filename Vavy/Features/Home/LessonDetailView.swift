import SwiftUI

/// One unit: its activities in order, with completion and best scores.
struct LessonDetailView: View {
    var pack: LessonPack
    @Environment(ProgressStore.self) private var progress
    @Environment(AppRouter.self) private var router
    @Environment(LLMService.self) private var llm

    var body: some View {
        let accent = Palette.accent(pack.accent)
        let done = progress.completedActivityIDs(in: pack.id)
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 6) {
                    Eyebrow("Bài \(pack.order)", color: accent.text)
                    Text(pack.title.vi).font(.vavy(30, .heavy)).tracking(-0.5)
                    Text([pack.title.en, pack.summary].compactMap { $0 }.joined(separator: " · "))
                        .font(.vavy(15)).foregroundStyle(Palette.muted)
                    ProgressBar(value: Double(done.count) / Double(max(pack.activities.count, 1)), fill: accent.fill, height: 8)
                        .padding(.top, 6)
                }

                VStack(spacing: 10) {
                    ForEach(pack.activities) { activity in
                        Button { router.start(activity, in: pack) } label: {
                            ActivityRow(activity: activity, isDone: done.contains(activity.id),
                                        best: progress.bestScore(pack: pack.id, activity: activity.id), accent: accent)
                        }
                        .buttonStyle(.plain)
                    }
                }

                ForEach(roleplays, id: \.0.id) { conversation, roleplay in
                    Button {
                        router.roleplay = RoleplayRequest(conversation: conversation, roleplay: roleplay)
                    } label: {
                        HStack(spacing: 14) {
                            Image(systemName: "sparkles").font(.system(size: 20, weight: .semibold)).foregroundStyle(Palette.aqua)
                                .frame(width: 44, height: 44).background(Palette.greenDeep, in: .rect(cornerRadius: 12))
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Nói tự do với \(conversation.partner.name)").font(.vavy(16, .bold))
                                Text(llm.isReady ? "Free conversation with AI · \(roleplay.setting)" : "Set up AI in Settings to unlock free conversation")
                                    .font(.vavy(13)).foregroundStyle(Palette.nightMuted).lineLimit(2)
                            }
                            Spacer()
                        }
                        .foregroundStyle(.white)
                        .padding(14)
                        .background(Palette.night, in: .rect(cornerRadius: 16))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(20)
        }
        .pageBackground()
        .navigationBarTitleDisplayMode(.inline)
    }

    private var roleplays: [(ConversationActivity, ConversationActivity.Roleplay)] {
        pack.activities.compactMap {
            if case .conversation(let c) = $0, let r = c.roleplay { (c, r) } else { nil }
        }
    }
}

struct ActivityRow: View {
    var activity: Activity
    var isDone: Bool
    var best: (score: Int, total: Int)?
    var accent: (fill: Color, soft: Color, text: Color)

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: isDone ? "checkmark" : activity.kind.symbol)
                .font(.system(size: 19, weight: .semibold))
                .foregroundStyle(isDone ? Palette.greenText : accent.text)
                .frame(width: 44, height: 44)
                .background(isDone ? Palette.mint : accent.soft, in: .rect(cornerRadius: 12))
            VStack(alignment: .leading, spacing: 2) {
                Text(activity.title.vi).font(.vavy(16, .bold))
                Text(detail).font(.vavy(13)).foregroundStyle(Palette.muted)
            }
            Spacer()
            Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.muted)
        }
        .padding(.horizontal, 14).padding(.vertical, 12)
        .card(radius: 16)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
        .accessibilityValue(isDone ? "Completed" : "Not started")
    }

    private var detail: String {
        var parts = [activity.title.en, "\(activity.itemCount) \(itemNoun)"]
        if let best, best.total > 0, activity.kind != .phrasebook { parts.append("best \(best.score)/\(best.total)") }
        return parts.joined(separator: " · ")
    }

    private var itemNoun: String {
        switch activity.kind {
        case .toneExplorer: "tones"
        case .quiz: "questions"
        case .phrasebook: "phrases"
        case .vocab: "cards"
        case .conversation: "turns"
        case .spotError, .buildSentence: "sentences"
        }
    }
}
