import SwiftData
import SwiftUI

/// Hội thoại tab: scripted scenes from the lessons and AI free conversation.
struct ConversationHubView: View {
    @Environment(ContentStore.self) private var content
    @Environment(ProgressStore.self) private var progress
    @Environment(AppRouter.self) private var router
    @Environment(LLMService.self) private var llm
    @State private var customScene = false
    @State private var showAllSaved = false

    var body: some View {
        let path = LearningPath(content: content, progress: progress)
        let scenes = path.conversations()
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Hội thoại").font(.vavy(30, .heavy)).tracking(-0.5)
                    Text("Speak a scene; every syllable's tone is checked.").font(.vavy(14)).foregroundStyle(Palette.muted)
                }

                VStack(alignment: .leading, spacing: 10) {
                    SectionTitle(vi: "Cảnh có kịch bản", en: "Scripted scenes")
                    ForEach(scenes, id: \.1.id) { pack, scene in
                        let done = progress.completedActivityIDs(in: pack.id).contains(scene.id)
                        Button { router.start(.conversation(scene), in: pack) } label: {
                            SceneRow(scene: scene, subtitle: "\(scene.title?.en ?? pack.title.en) · \(scene.turns.count) turns", isDone: done)
                        }
                        .buttonStyle(.plain)
                    }
                }

                VStack(alignment: .leading, spacing: 10) {
                    SectionTitle(vi: "Nói tự do với AI", en: "Free conversation")
                    if !llm.isReady {
                        AIStatusBanner()
                    }
                    ForEach(scenes.filter { $0.1.roleplay != nil }, id: \.1.id) { _, scene in
                        Button {
                            router.roleplay = RoleplayRequest(conversation: scene, roleplay: scene.roleplay!)
                        } label: {
                            SceneRow(scene: scene, subtitle: scene.roleplay!.setting, isDone: false, dark: true)
                        }
                        .buttonStyle(.plain)
                        .disabled(!llm.isReady)
                    }
                    Button { customScene = true } label: {
                        Label("Tạo cảnh mới · Custom scene", systemImage: "plus.bubble").font(.vavy(15, .bold))
                            .frame(maxWidth: .infinity, minHeight: 52)
                    }
                    .buttonStyle(.secondary)
                    .disabled(!llm.isReady)
                }

                let saved = progress.savedConversations()
                if !saved.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        SectionTitle(vi: "Đã lưu", en: "Saved chats")
                        ForEach(saved.prefix(3)) { conversation in
                            SavedConversationRow(conversation: conversation)
                        }
                        if saved.count > 3 {
                            Button("Xem tất cả · See all \(saved.count)") { showAllSaved = true }
                                .font(.vavy(14, .bold)).foregroundStyle(Palette.greenText)
                        }
                    }
                }

                let slips = progress.recentSlips()
                if !slips.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Eyebrow("Thanh cần luyện · Tones to drill")
                        ForEach(slips, id: \.persistentModelID) { slip in
                            Text("\(Text(slip.word).bold()): \(slip.expectedTone) heard as \(slip.heardTone)").font(.vavy(14))
                        }
                        Button("Luyện thanh →") { router.tab = .tones }.font(.vavy(14, .bold)).foregroundStyle(Palette.greenText)
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .card(radius: 16)
                }
            }
            .padding(20)
        }
        .pageBackground()
        .toolbar(.hidden, for: .navigationBar)
        .sheet(isPresented: $customScene) { CustomSceneSheet() }
        .navigationDestination(isPresented: $showAllSaved) { SavedConversationsView() }
        .task { await llm.refresh() }
    }
}

struct SceneRow: View {
    var scene: ConversationActivity
    var subtitle: String
    var isDone: Bool
    var dark = false

    var body: some View {
        HStack(spacing: 14) {
            Text(scene.partner.avatarInitial).font(.vavy(16, .heavy))
                .foregroundStyle(dark ? Palette.aqua : Palette.clayText)
                .frame(width: 44, height: 44)
                .background(dark ? Palette.greenDeep : Palette.blush, in: .circle)
            VStack(alignment: .leading, spacing: 2) {
                Text("\(scene.partner.name)\(scene.partner.place.map { " · \($0)" } ?? "")").font(.vavy(16, .bold))
                Text(subtitle).font(.vavy(13)).foregroundStyle(dark ? Palette.nightMuted : Palette.muted).lineLimit(2)
            }
            Spacer()
            if isDone { Image(systemName: "checkmark.circle.fill").foregroundStyle(Palette.greenText) }
            Image(systemName: dark ? "sparkles" : "chevron.right").font(.system(size: 13, weight: .semibold))
                .foregroundStyle(dark ? Palette.aqua : Palette.muted)
        }
        .foregroundStyle(dark ? .white : Palette.ink)
        .padding(.horizontal, 14).padding(.vertical, 12)
        .background(dark ? Palette.night : Palette.surface, in: .rect(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(dark ? .clear : Palette.line))
        .contentShape(.rect)
    }
}

/// A saved AI role-play; tap to reread and continue it.
struct SavedConversationRow: View {
    var conversation: SavedConversation
    @Environment(AppRouter.self) private var router
    @Environment(ProgressStore.self) private var progress

    var body: some View {
        Button(action: resume) {
            HStack(spacing: 14) {
                Text(conversation.scene?.partner.avatarInitial ?? "?").font(.vavy(16, .heavy))
                    .foregroundStyle(Palette.aqua)
                    .frame(width: 44, height: 44)
                    .background(Palette.greenDeep, in: .circle)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(conversation.partnerName).font(.vavy(16, .bold))
                        Text(conversation.updatedAt, format: .relative(presentation: .named)).font(.vavy(12))
                            .foregroundStyle(Palette.muted)
                    }
                    Text(conversation.setting).font(.vavy(12)).foregroundStyle(Palette.muted).lineLimit(1)
                    Text(conversation.lastLine).font(.vavy(14)).foregroundStyle(Palette.mutedStrong).lineLimit(1)
                }
                Spacer()
                if conversation.finished { Image(systemName: "checkmark.circle.fill").foregroundStyle(Palette.greenText) }
                Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.muted)
            }
            .foregroundStyle(Palette.ink)
            .padding(.horizontal, 14).padding(.vertical, 12)
            .card(radius: 16)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button("Xoá · Delete", systemImage: "trash", role: .destructive) { progress.deleteConversation(conversation) }
        }
        .accessibilityHint("Continues this conversation")
    }

    private func resume() {
        guard let scene = conversation.scene, let roleplay = scene.roleplay else { return }
        router.roleplay = RoleplayRequest(conversation: scene, roleplay: roleplay, savedID: conversation.id)
    }
}

/// Every saved AI role-play, newest first.
struct SavedConversationsView: View {
    @Environment(ProgressStore.self) private var progress

    var body: some View {
        List {
            ForEach(progress.savedConversations()) { conversation in
                SavedConversationRow(conversation: conversation)
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 5, leading: 20, bottom: 5, trailing: 20))
                    .swipeActions {
                        Button("Xoá", systemImage: "trash", role: .destructive) { progress.deleteConversation(conversation) }
                    }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .pageBackground()
        .navigationTitle("Đã lưu · Saved chats")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
    }
}

struct AIStatusBanner: View {
    @Environment(LLMService.self) private var llm
    @Environment(AppRouter.self) private var router

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "sparkles").foregroundStyle(Palette.goldInk)
            VStack(alignment: .leading, spacing: 6) {
                Text(llm.availability.message ?? "AI is not set up.").font(.vavy(13)).foregroundStyle(Palette.goldInk)
                Button("Open AI settings") { router.showSettings = true }.font(.vavy(13, .bold)).foregroundStyle(Palette.greenText)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.goldSoft, in: .rect(cornerRadius: 14))
    }
}

/// Lets the learner describe any scene for AI role-play.
struct CustomSceneSheet: View {
    @Environment(AppRouter.self) private var router
    @Environment(AppSettings.self) private var settings
    @Environment(\.dismiss) private var dismiss
    @State private var partner = "Chị Mai"
    @State private var setting = ""
    @State private var goals = ""

    var body: some View {
        NavigationStack {
            Form {
                Section("Partner") {
                    TextField("Name, e.g. Anh Hùng", text: $partner)
                }
                Section {
                    TextField("e.g. Checking in at a hotel in Đà Nẵng", text: $setting, axis: .vertical)
                } header: { Text("Scene") }
                Section {
                    TextField("One per line, e.g. Give your name", text: $goals, axis: .vertical).lineLimit(3...6)
                } header: { Text("Your goals") } footer: { Text("The partner speaks \(settings.dialect.shortLabel) Vietnamese. Change the dialect in Settings.") }
            }
            .navigationTitle("Cảnh mới · New scene")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Huỷ") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Bắt đầu") {
                        let name = partner.trimmingCharacters(in: .whitespaces).isEmpty ? "Chị Mai" : partner
                        let goalList = goals.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
                        let roleplay = ConversationActivity.Roleplay(
                            persona: "\(name), a friendly local person in this scene.",
                            setting: setting,
                            goals: goalList.isEmpty ? ["Have a short, natural conversation"] : goalList,
                            opening: nil)
                        let scene = ConversationActivity(id: "custom-\(UUID().uuidString.prefix(6))", title: nil,
                                                         partner: .init(name: name, place: nil, initial: nil),
                                                         dialect: settings.dialect, turns: [], roleplay: roleplay)
                        dismiss()
                        router.roleplay = RoleplayRequest(conversation: scene, roleplay: roleplay)
                    }
                    .disabled(setting.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }
}
