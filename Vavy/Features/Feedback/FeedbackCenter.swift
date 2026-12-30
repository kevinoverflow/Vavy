import Observation
import SwiftUI
import UIKit

extension Notification.Name {
    static let deviceDidShake = Notification.Name("VavyDeviceDidShake")
}

/// Forwards the shake gesture (or Device › Shake in the simulator) to the app.
extension UIWindow {
    open override func motionEnded(_ motion: UIEvent.EventSubtype, with event: UIEvent?) {
        super.motionEnded(motion, with: event)
        if motion == .motionShake {
            NotificationCenter.default.post(name: .deviceDidShake, object: self)
        }
    }
}

/// One saved piece of feedback: a folder with the screenshot, the annotated copy and a note.
struct FeedbackItem: Identifiable, Codable, Hashable {
    enum Category: String, Codable, CaseIterable, Identifiable {
        case bug, idea, design, content
        var id: String { rawValue }
        var label: String {
            switch self {
            case .bug: "Lỗi · Bug"
            case .idea: "Ý tưởng · Idea"
            case .design: "Thiết kế · Design"
            case .content: "Nội dung · Content"
            }
        }
        var symbol: String {
            switch self {
            case .bug: "ladybug"
            case .idea: "lightbulb"
            case .design: "paintpalette"
            case .content: "text.book.closed"
            }
        }
    }

    var id: String
    var date: Date
    var category: Category
    var note: String
    var context: [String: String]

    var folder: URL { FeedbackCenter.directory.appending(path: id, directoryHint: .isDirectory) }
    var annotatedURL: URL { folder.appending(path: "annotated.png") }
    var screenshotURL: URL { folder.appending(path: "screenshot.png") }
    var markdownURL: URL { folder.appending(path: "feedback.md") }
}

/// Captures the screen on shake, presents the annotation editor above everything,
/// and stores feedback in Documents/Feedback (visible in the Files app).
@Observable
final class FeedbackCenter {
    static var directory: URL { URL.documentsDirectory.appending(path: "Feedback", directoryHint: .isDirectory) }

    private(set) var items: [FeedbackItem] = []
    /// Describes what is on screen; set by the root view.
    @ObservationIgnored var contextProvider: () -> [String: String] = { [:] }
    @ObservationIgnored private var isPresenting = false
    @ObservationIgnored private var observer: NSObjectProtocol?
    private let settings: AppSettings

    init(settings: AppSettings) {
        self.settings = settings
        reload()
        observer = NotificationCenter.default.addObserver(forName: .deviceDidShake, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.settings.shakeForFeedback else { return }
                self.begin()
            }
        }
    }

    // MARK: Capture and present

    /// Takes a screenshot of the key window and opens the editor on top of whatever is showing.
    func begin() {
        guard !isPresenting, let window = Self.keyWindow, let top = Self.topViewController(from: window.rootViewController) else { return }
        let screenshot = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: false)
        }
        let context = contextProvider()
        isPresenting = true
        UINotificationFeedbackGenerator().notificationOccurred(.success)

        let editor = FeedbackEditorView(screenshot: screenshot, context: context) { [weak self] in
            top.presentedViewController?.dismiss(animated: true)
            self?.isPresenting = false
        }
        .environment(self)
        let host = UIHostingController(rootView: editor)
        host.modalPresentationStyle = .fullScreen
        top.present(host, animated: true)
    }

    private static var keyWindow: UIWindow? {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
            .first { $0.isKeyWindow }
    }

    private static func topViewController(from root: UIViewController?) -> UIViewController? {
        var top = root
        while let presented = top?.presentedViewController, !presented.isBeingDismissed { top = presented }
        return top
    }

    // MARK: Storage

    func reload() {
        let folders = (try? FileManager.default.contentsOfDirectory(at: Self.directory, includingPropertiesForKeys: nil)) ?? []
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        items = folders.compactMap { folder in
            guard let data = try? Data(contentsOf: folder.appending(path: "feedback.json")) else { return nil }
            return try? decoder.decode(FeedbackItem.self, from: data)
        }
        .sorted { $0.date > $1.date }
    }

    @discardableResult
    func save(screenshot: UIImage, annotated: UIImage, category: FeedbackItem.Category, note: String,
              context: [String: String], date: Date = .now) throws -> FeedbackItem {
        // Whole seconds, so the item equals what feedback.json (ISO 8601) reads back.
        let date = Date(timeIntervalSince1970: date.timeIntervalSince1970.rounded(.down))
        let stamp = Self.folderFormatter.string(from: date)
        let item = FeedbackItem(id: "\(stamp)-\(category.rawValue)", date: date, category: category,
                                note: note.trimmingCharacters(in: .whitespacesAndNewlines), context: context)
        try FileManager.default.createDirectory(at: item.folder, withIntermediateDirectories: true)
        try screenshot.pngData()?.write(to: item.screenshotURL, options: .atomic)
        try annotated.pngData()?.write(to: item.annotatedURL, options: .atomic)

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(item).write(to: item.folder.appending(path: "feedback.json"), options: .atomic)
        try Data(Self.markdown(for: item).utf8).write(to: item.markdownURL, options: .atomic)
        reload()
        return item
    }

    func delete(_ item: FeedbackItem) {
        try? FileManager.default.removeItem(at: item.folder)
        reload()
    }

    /// A readable summary that travels with the images, e.g. to paste into a chat.
    static func markdown(for item: FeedbackItem) -> String {
        var lines = [
            "# Vavy feedback: \(item.category.rawValue)",
            "",
            "- Date: \(ISO8601DateFormatter().string(from: item.date))",
            "- Screenshot: screenshot.png (annotated: annotated.png)",
            "",
            "## Note",
            "",
            item.note.isEmpty ? "_(no note)_" : item.note,
            "",
            "## Context",
            "",
        ]
        lines += item.context.keys.sorted().map { "- \($0): \(item.context[$0] ?? "")" }
        return lines.joined(separator: "\n") + "\n"
    }

    private static let folderFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd_HHmmss"
        return f
    }()

    /// Facts about the device and build that help reproduce a problem.
    static func baseContext() -> [String: String] {
        let info = Bundle.main.infoDictionary ?? [:]
        let device = UIDevice.current
        var context = [
            "app.version": "\(info["CFBundleShortVersionString"] as? String ?? "?") (\(info["CFBundleVersion"] as? String ?? "?"))",
            "device.model": device.model,
            "device.system": "\(device.systemName) \(device.systemVersion)",
            "screen.size": keyWindow.map { "\(Int($0.bounds.width))×\(Int($0.bounds.height)) pt" } ?? "?",
            "appearance": UITraitCollection.current.userInterfaceStyle == .dark ? "dark" : "light",
            "text.size": UITraitCollection.current.preferredContentSizeCategory.rawValue,
        ]
        #if targetEnvironment(simulator)
        context["device.model"] = "Simulator (\(ProcessInfo.processInfo.environment["SIMULATOR_DEVICE_NAME"] ?? device.model))"
        #endif
        return context
    }
}
