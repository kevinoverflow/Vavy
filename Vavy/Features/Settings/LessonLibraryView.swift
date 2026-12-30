import CoreTransferable
import SwiftUI
import UniformTypeIdentifiers

struct LessonLibraryView: View {
    @Environment(ContentStore.self) private var content
    @Environment(LLMService.self) private var llm

    @State private var importingFile = false
    @State private var showURL = false
    @State private var showGenerate = false
    @State private var message: (text: String, isError: Bool)?

    var body: some View {
        List {
            if let message {
                Section {
                    Label(message.text, systemImage: message.isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                        .foregroundStyle(message.isError ? Palette.clayText : Palette.greenText)
                        .font(.footnote)
                }
            }

            Section {
                ForEach(content.entries) { entry in
                    HStack(spacing: 12) {
                        Image(systemName: entry.pack.icon ?? "book").frame(width: 28).foregroundStyle(Palette.accent(entry.pack.accent).text)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(entry.pack.order) · \(entry.pack.title.vi)").font(.headline)
                            Text("\(entry.pack.title.en) · \(entry.pack.activities.count) activities · \(entry.pack.id)")
                                .font(.caption).foregroundStyle(Palette.muted)
                        }
                        Spacer()
                        Text(entry.source == .bundled ? "Built-in" : "Imported")
                            .font(.caption2.bold())
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(entry.source == .bundled ? Palette.mint : Palette.blush, in: .capsule)
                    }
                    .contextMenu {
                        ShareLink(item: PackFile(pack: entry.pack), preview: SharePreview("\(entry.pack.id).json")) {
                            Label("Share JSON", systemImage: "square.and.arrow.up")
                        }
                    }
                    .swipeActions {
                        if entry.source == .imported {
                            Button("Delete", role: .destructive) { delete(entry) }
                        }
                        ShareLink(item: PackFile(pack: entry.pack), preview: SharePreview("\(entry.pack.id).json")) {
                            Label("Share", systemImage: "square.and.arrow.up")
                        }
                        .tint(Palette.green)
                    }
                }
            } header: {
                Text("Packs")
            } footer: {
                Text("An imported pack with the same id as a built-in one replaces it. Swipe to share a pack's JSON or delete an imported one.")
            }

            if !content.failures.isEmpty {
                Section("Could not load") {
                    ForEach(content.failures) { failure in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(failure.file).font(.subheadline.bold())
                            Text(failure.message).font(.caption).foregroundStyle(Palette.clayText)
                        }
                    }
                }
            }
        }
        .navigationTitle("Bài học")
        .toolbar {
            Menu {
                Button { importingFile = true } label: { Label("Import from Files", systemImage: "folder") }
                Button { showURL = true } label: { Label("Import from URL", systemImage: "link") }
                Button { showGenerate = true } label: { Label("Generate with AI", systemImage: "sparkles") }
                    .disabled(llm.client == nil)
            } label: {
                Image(systemName: "plus")
            }
            .accessibilityLabel("Add lessons")
        }
        .fileImporter(isPresented: $importingFile, allowedContentTypes: [.json], allowsMultipleSelection: true) { result in
            importFiles(result)
        }
        .sheet(isPresented: $showURL) { ImportURLSheet { message = $0 } }
        .sheet(isPresented: $showGenerate) { GenerateLessonSheet { message = $0 } }
    }

    private func importFiles(_ result: Result<[URL], Error>) {
        do {
            var titles: [String] = []
            for url in try result.get() {
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                titles += try content.install(data: Data(contentsOf: url)).map(\.title.vi)
            }
            message = ("Imported \(titles.joined(separator: ", ")).", false)
        } catch {
            message = ((error as? LocalizedError)?.errorDescription ?? error.localizedDescription, true)
        }
    }

    private func delete(_ entry: ContentStore.Entry) {
        do {
            try content.delete(entry)
            message = ("Deleted \(entry.pack.title.vi).", false)
        } catch {
            message = (error.localizedDescription, true)
        }
    }
}

/// Exports a pack as a .json file for sharing.
struct PackFile: Transferable {
    var pack: LessonPack

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .json) { file in
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
            let url = URL.temporaryDirectory.appending(path: "\(file.pack.id).json")
            try encoder.encode(file.pack).write(to: url, options: .atomic)
            return SentTransferredFile(url)
        }
    }
}

struct ImportURLSheet: View {
    var onResult: ((text: String, isError: Bool)) -> Void
    @Environment(ContentStore.self) private var content
    @Environment(AppSettings.self) private var settings
    @Environment(\.dismiss) private var dismiss
    @State private var url = ""
    @State private var loading = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("https://example.com/lessons/market.json", text: $url, axis: .vertical)
                        .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                } footer: {
                    Text("A single pack, an array of packs, or a catalog: {\"packs\": [\"pack-1.json\", \"https://…/pack-2.json\"]}.")
                }
                if let error {
                    Text(error).foregroundStyle(Palette.clayText).font(.footnote)
                }
            }
            .navigationTitle("Import from URL")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Huỷ") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    if loading { ProgressView() } else {
                        Button("Tải về") { Task { await load() } }.disabled(url.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }
            }
            .onAppear { url = settings.lessonCatalogURL }
        }
        .presentationDetents([.medium])
    }

    private func load() async {
        loading = true
        error = nil
        do {
            let packs = try await LessonDownloader.fetch(url, into: content)
            settings.lessonCatalogURL = url
            onResult(("Imported \(packs.map(\.title.vi).joined(separator: ", ")).", false))
            dismiss()
        } catch {
            self.error = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
        loading = false
    }
}

struct GenerateLessonSheet: View {
    var onResult: ((text: String, isError: Bool)) -> Void
    @Environment(ContentStore.self) private var content
    @Environment(LLMService.self) private var llm
    @Environment(AppSettings.self) private var settings
    @Environment(\.dismiss) private var dismiss

    @State private var topic = ""
    @State private var level = "Beginner (A1)"
    @State private var status: String?
    @State private var error: String?
    @State private var task: Task<Void, Never>?

    private let levels = ["Beginner (A1)", "Elementary (A2)", "Intermediate (B1)"]
    private let ideas = ["Ở chợ · At the market", "Đi taxi · Taking a taxi", "Gia đình · Family", "Thời tiết · Weather", "Khách sạn · At the hotel"]

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Topic, e.g. ordering bánh mì", text: $topic, axis: .vertical)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack {
                            ForEach(ideas, id: \.self) { idea in
                                Button(idea) { topic = idea }.buttonStyle(.bordered).font(.caption)
                            }
                        }
                    }
                    Picker("Level", selection: $level) { ForEach(levels, id: \.self) { Text($0) } }
                    LabeledContent("Dialect", value: settings.dialect.shortLabel)
                } footer: {
                    Text("The AI writes a complete pack (phrasebook, flashcards, quiz, conversation, challenges) in the same JSON format as the built-in lessons. It is checked before it's saved. Check the Vietnamese with a native speaker when you can.")
                }
                if let status {
                    Section { HStack { ProgressView(); Text(status).font(.footnote) } }
                }
                if let error {
                    Section { Text(error).foregroundStyle(Palette.clayText).font(.footnote) }
                }
            }
            .navigationTitle("Generate a lesson")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Huỷ") { task?.cancel(); dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Tạo") { generate() }
                        .disabled(topic.trimmingCharacters(in: .whitespaces).isEmpty || status != nil)
                }
            }
        }
        .interactiveDismissDisabled(status != nil)
    }

    private func generate() {
        error = nil
        status = "Starting…"
        task = Task {
            do {
                let pack = try await LessonGenerator.generate(topic: topic, level: level, dialect: settings.dialect,
                                                              llm: llm, store: content) { status = $0 }
                onResult(("Created “\(pack.title.vi)” with \(pack.activities.count) activities.", false))
                dismiss()
            } catch {
                self.error = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            }
            status = nil
        }
    }
}
