import Foundation
import Observation

/// Loads lesson packs from the app bundle and from the user's imported packs folder.
/// An imported pack with the same id as a bundled one replaces it.
@Observable
final class ContentStore {
    enum Source: String { case bundled, imported }

    struct Entry: Identifiable, Hashable {
        var pack: LessonPack
        var source: Source
        var fileURL: URL?
        var id: String { pack.id }
    }

    struct LoadFailure: Identifiable, Hashable {
        var file: String
        var message: String
        var id: String { file }
    }

    enum ImportError: LocalizedError {
        case empty
        case invalid([String])
        case decoding(String)

        var errorDescription: String? {
            switch self {
            case .empty: "The file contains no lesson packs."
            case .invalid(let issues): "The lesson pack has problems:\n• " + issues.joined(separator: "\n• ")
            case .decoding(let message): "This is not a valid lesson pack. \(message)"
            }
        }
    }

    private(set) var entries: [Entry] = []
    private(set) var failures: [LoadFailure] = []

    var packs: [LessonPack] { entries.map(\.pack) }

    private let bundle: Bundle
    private let importDirectory: URL

    init(bundle: Bundle = .main, importDirectory: URL = ContentStore.defaultImportDirectory) {
        self.bundle = bundle
        self.importDirectory = importDirectory
        reload()
    }

    static var defaultImportDirectory: URL {
        URL.applicationSupportDirectory.appending(path: "Lessons", directoryHint: .isDirectory)
    }

    func pack(_ id: String) -> LessonPack? { entries.first { $0.pack.id == id }?.pack }
    func entry(_ id: String) -> Entry? { entries.first { $0.pack.id == id } }

    func reload() {
        var byID: [String: Entry] = [:]
        var failures: [LoadFailure] = []

        let bundled = (bundle.urls(forResourcesWithExtension: "json", subdirectory: nil) ?? [])
            .filter { $0.lastPathComponent.hasPrefix("lesson-") }
        for url in bundled {
            load(url, source: .bundled, into: &byID, failures: &failures)
        }
        let imported = (try? FileManager.default.contentsOfDirectory(at: importDirectory, includingPropertiesForKeys: nil)) ?? []
        for url in imported where url.pathExtension.lowercased() == "json" {
            load(url, source: .imported, into: &byID, failures: &failures)
        }

        entries = byID.values.sorted { ($0.pack.order, $0.pack.id) < ($1.pack.order, $1.pack.id) }
        self.failures = failures.sorted { $0.file < $1.file }
    }

    private func load(_ url: URL, source: Source, into byID: inout [String: Entry], failures: inout [LoadFailure]) {
        do {
            let data = try Data(contentsOf: url)
            for pack in try Self.decodePacks(from: data) {
                let issues = LessonValidator.validate(pack)
                if !issues.isEmpty {
                    failures.append(LoadFailure(file: url.lastPathComponent, message: issues.map(\.errorDescription!).joined(separator: "\n")))
                    continue
                }
                byID[pack.id] = Entry(pack: pack, source: source, fileURL: url)
            }
        } catch {
            failures.append(LoadFailure(file: url.lastPathComponent, message: LessonValidator.describe(error)))
        }
    }

    /// Accepts a single pack, an array of packs, or `{"packs": [...]}`.
    static func decodePacks(from data: Data) throws -> [LessonPack] {
        let decoder = JSONDecoder()
        do {
            return [try decoder.decode(LessonPack.self, from: data)]
        } catch let singleError {
            if let many = try? decoder.decode([LessonPack].self, from: data) { return many }
            struct Wrapper: Decodable { var packs: [LessonPack] }
            if let wrapped = try? decoder.decode(Wrapper.self, from: data) { return wrapped.packs }
            throw ImportError.decoding(LessonValidator.describe(singleError))
        }
    }

    /// Validates and saves packs into the imported folder. Returns the installed packs.
    @discardableResult
    func install(data: Data) throws -> [LessonPack] {
        let packs = try Self.decodePacks(from: data)
        guard !packs.isEmpty else { throw ImportError.empty }
        let issues = packs.flatMap { pack in LessonValidator.validate(pack).map { "\(pack.id) → \($0.errorDescription ?? "")" } }
        guard issues.isEmpty else { throw ImportError.invalid(issues) }

        try FileManager.default.createDirectory(at: importDirectory, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        for pack in packs {
            let url = importDirectory.appending(path: "\(pack.id).json")
            try encoder.encode(pack).write(to: url, options: .atomic)
        }
        reload()
        return packs
    }

    func install(pack: LessonPack) throws {
        let encoder = JSONEncoder()
        try install(data: try encoder.encode(pack))
    }

    func delete(_ entry: Entry) throws {
        guard entry.source == .imported, let url = entry.fileURL else { return }
        try FileManager.default.removeItem(at: url)
        reload()
    }

    /// Pretty-printed JSON for sharing a pack.
    func exportData(for pack: LessonPack) -> Data? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try? encoder.encode(pack)
    }

    var nextOrder: Int { (entries.map(\.pack.order).max() ?? 0) + 1 }
}
