import Foundation
import Observation
import SwiftUI

/// App-wide navigation state: selected tab, the running activity, and sheets.
@Observable
final class AppRouter {
    enum Tab: Hashable { case home, tones, conversation, vocab, phrases }

    var tab: Tab = .home
    var session: ActivitySession?
    var lookup: LookupRequest?
    var roleplay: RoleplayRequest?
    var showSettings = false

    func start(_ activity: Activity, in pack: LessonPack, recordsProgress: Bool = true) {
        session = ActivitySession(packID: pack.id, packTitle: pack.title, glossary: pack.glossary ?? [:], activity: activity, recordsProgress: recordsProgress)
    }

    func lookUp(_ word: String, context: String? = nil, gloss: String? = nil) {
        lookup = LookupRequest(word: word, context: context, gloss: gloss)
    }
}

struct ActivitySession: Identifiable {
    let id = UUID()
    var packID: String
    var packTitle: Bilingual
    var glossary: [String: String]
    var activity: Activity
    /// False for mixed practice sessions that only award XP.
    var recordsProgress: Bool
}

struct LookupRequest: Identifiable {
    let id = UUID()
    var word: String
    var context: String?
    var gloss: String?
}

struct RoleplayRequest: Identifiable {
    let id = UUID()
    var conversation: ConversationActivity
    var roleplay: ConversationActivity.Roleplay
    /// Set to continue a saved conversation instead of starting the scene fresh.
    var savedID: UUID?
}

/// Lets an activity close itself and report its score.
struct ActivityControls {
    var close: () -> Void
    var finish: (_ score: Int, _ total: Int, _ xp: Int) -> Void
}

extension EnvironmentValues {
    @Entry var activityControls: ActivityControls?
}
