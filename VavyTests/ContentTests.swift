import Foundation
import UIKit
import SwiftData
import Testing
@testable import Vavy

@MainActor
struct ContentTests {
    private func makeStore() -> (ContentStore, URL) {
        let dir = URL.temporaryDirectory.appending(path: "VavyTests-\(UUID().uuidString)")
        return (ContentStore(bundle: .main, importDirectory: dir), dir)
    }

    @Test func bundledPacksLoadWithoutFailures() {
        let (store, _) = makeStore()
        #expect(store.failures.isEmpty, "\(store.failures)")
        #expect(store.packs.map(\.id) == ["greetings", "tones", "pho-stall", "words-people", "numbers", "words-time-1",
                                          "words-time-2", "directions", "words-verbs-1", "words-verbs-2", "family",
                                          "words-feelings-1", "words-feelings-2", "outings", "words-home", "cafe",
                                          "words-describe-1", "words-describe-2", "grab", "words-little", "places", "shopping",
                                          "words-talk", "clothes", "words-body", "airport", "words-life-1", "words-life-2",
                                          "meetup", "genz", "words-stories"])
    }

    @Test func bundledPrerequisitesExist() {
        let (store, _) = makeStore()
        for pack in store.packs {
            for required in pack.requires ?? [] { #expect(store.pack(required) != nil, "\(pack.id) requires missing \(required)") }
        }
    }

    // MARK: Content QA

    @Test func spotErrorItemsAreToneTwins() {
        let (store, _) = makeStore()
        for pack in store.packs {
            for case .spotError(let spot) in pack.activities {
                for item in spot.items {
                    #expect(Tone.stripTone(item.wrong.lowercased()) == Tone.stripTone(item.correct.lowercased()),
                            "\(pack.id): \(item.wrong) / \(item.correct) differ by more than the tone")
                    #expect(Tone.of(item.wrong) != Tone.of(item.correct))
                }
            }
        }
    }

    @Test func buildAnswersMatchTheirSentence() {
        let (store, _) = makeStore()
        for pack in store.packs {
            for case .buildSentence(let build) in pack.activities {
                for item in build.items {
                    #expect(item.answer == Syllables.split(item.vi), "\(pack.id): \(item.vi)")
                    for word in item.answer + item.distractors {
                        #expect(pack.gloss(for: word) != nil, "\(pack.id): no gloss for “\(word)”")
                    }
                    for twin in item.distractors {
                        #expect(!item.answer.contains(twin), "\(pack.id): distractor \(twin) is also an answer word")
                    }
                }
            }
        }
    }

    @Test func toneExplorerWordsCoverEveryTone() {
        let (store, _) = makeStore()
        let explorer = try! #require(LearningPath(content: store, progress: ProgressStore(context: Self.memoryContext())).toneExplorer())
        #expect(Set(explorer.1.words.map(\.tone)) == Set(Tone.allCases))
    }

    // MARK: Decoding and validation

    @Test func decodesArrayAndWrapperForms() throws {
        let (store, _) = makeStore()
        let encoder = JSONEncoder()
        let packs = Array(store.packs.prefix(2))
        #expect(try ContentStore.decodePacks(from: encoder.encode(packs)).count == 2)
        struct Wrapper: Encodable { var packs: [LessonPack] }
        #expect(try ContentStore.decodePacks(from: encoder.encode(Wrapper(packs: packs))).count == 2)
    }

    @Test func plainStringBilingualDecodes() throws {
        let json = #"{"schemaVersion":1,"id":"x","order":9,"title":"Chợ","activities":[{"type":"vocab","id":"v","cards":[{"vi":"chợ","en":"market"}]}]}"#
        let pack = try #require(try ContentStore.decodePacks(from: Data(json.utf8)).first)
        #expect(pack.title.vi == "Chợ")
        #expect(pack.title.en == "Chợ")
    }

    @Test func unknownActivityTypeGivesAReadableError() {
        let json = #"{"schemaVersion":1,"id":"x","order":9,"title":"X","activities":[{"type":"karaoke","id":"k"}]}"#
        #expect {
            try ContentStore.decodePacks(from: Data(json.utf8))
        } throws: { error in
            (error as? LocalizedError)?.errorDescription?.contains("karaoke") == true
        }
    }

    @Test func validatorCatchesBadIndices() {
        let pack = LessonPack(schemaVersion: 1, id: "bad", order: 1, title: Bilingual(vi: "X", en: "X"),
                              activities: [
                                  .quiz(QuizActivity(id: "q", questions: [.init(ask: Bilingual(vi: "a", en: "a"), prompt: "p", options: ["a", "b"], answer: 5)])),
                                  .spotError(SpotErrorActivity(id: "s", items: [.init(words: ["a"], index: 3, correct: "á", wrongMeaning: "", literal: "", en: "")])),
                              ])
        let issues = LessonValidator.validate(pack)
        #expect(issues.contains { $0.path.contains("answer") })
        #expect(issues.contains { $0.path.contains("index") })
    }

    @Test func installReplacesBundledPackAndCanBeDeleted() throws {
        let (store, _) = makeStore()
        var pack = try #require(store.pack("greetings"))
        pack.title = Bilingual(vi: "Chào hỏi 2", en: "Greetings 2")
        try store.install(pack: pack)
        #expect(store.pack("greetings")?.title.vi == "Chào hỏi 2")
        #expect(store.entry("greetings")?.source == .imported)
        try store.delete(try #require(store.entry("greetings")))
        #expect(store.pack("greetings")?.title.vi == "Chào hỏi")
    }

    // MARK: Learning path

    static func memoryContext() -> ModelContext {
        let container = try! ModelContainer(for: ActivityRecord.self, CardState.self, XPEvent.self, ToneSlip.self, ToneAttempt.self, SavedConversation.self,
                                            configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        return ModelContext(container)
    }

    @Test func unitsUnlockInOrder() throws {
        let (store, _) = makeStore()
        let progress = ProgressStore(context: Self.memoryContext())
        let path = LearningPath(content: store, progress: progress)
        let greetings = try #require(store.pack("greetings"))
        let tones = try #require(store.pack("tones"))
        #expect(path.status(greetings) == .new)
        if case .locked = path.status(tones) {} else { Issue.record("tones should start locked") }

        for activity in greetings.activities {
            progress.recordCompletion(pack: greetings.id, activity: activity.id, score: 1, total: 1, xp: 1)
        }
        #expect(path.status(greetings) == .complete)
        #expect(path.status(tones) == .new)
        #expect(path.nextActivity()?.0.id == "tones")
    }

    @Test func spacedRepetitionSchedulesAndCountsOnlyPasses() {
        let progress = ProgressStore(context: Self.memoryContext())
        progress.rate(.again, key: "p/x", counted: false)
        #expect(!progress.isLearned("p/x"))
        progress.rate(.good, key: "p/x")
        #expect(progress.isLearned("p/x"))
        #expect(!progress.isDue("p/x"))
        #expect(ProgressStore.schedule(.good, interval: 0, ease: 2.5).minutes == 1440)
        #expect(ProgressStore.schedule(.easy, interval: 0, ease: 2.5).minutes == 4 * 1440)
        #expect(ProgressStore.intervalLabel(minutes: 10) == "10 phút")
        #expect(ProgressStore.intervalLabel(minutes: 4 * 1440) == "4 ngày")
    }

    @Test func streakCountsConsecutiveDays() {
        let context = Self.memoryContext()
        let progress = ProgressStore(context: context)
        let cal = Calendar.current
        for daysAgo in [0, 1, 2, 4] {
            context.insert(XPEvent(amount: 1, reason: "t", date: cal.date(byAdding: .day, value: -daysAgo, to: .now)!))
        }
        #expect(progress.streak == 3)
    }

    @Test func savedConversationRoundTripsAndUpdatesInPlace() throws {
        let progress = ProgressStore(context: Self.memoryContext())
        let scene = ConversationActivity(id: "s", title: nil, partner: .init(name: "Chị Mai", place: nil, initial: nil), dialect: .north,
                                         turns: [], roleplay: .init(persona: "p", setting: "Ở chợ", goals: ["Mua cam"], opening: nil))
        let id = UUID()
        progress.saveConversation(id: id, scene: scene, lines: [RoleplayLine(fromUser: false, vi: "Chào em!")],
                                  history: [.system("sys")], finished: false)
        progress.saveConversation(id: id, scene: scene,
                                  lines: [RoleplayLine(fromUser: false, vi: "Chào em!"), RoleplayLine(fromUser: true, vi: "Chào chị.")],
                                  history: [.system("sys"), .user("Chào chị.")], finished: true)
        let saved = try #require(progress.savedConversations().first)
        #expect(progress.savedConversations().count == 1)
        #expect(saved.scene == scene)
        #expect(saved.lines.map(\.vi) == ["Chào em!", "Chào chị."])
        #expect(saved.history.count == 2)
        #expect(saved.lastLine == "Chào chị.")
        #expect(saved.finished)
        progress.deleteConversation(saved)
        #expect(progress.savedConversations().isEmpty)
    }
}

@MainActor
struct FeedbackTests {
    @Test func savesAnnotatedBundleWithMarkdownSummary() throws {
        let center = FeedbackCenter(settings: AppSettings(defaults: UserDefaults(suiteName: "VavyTests-\(UUID())")!))
        let image = UIGraphicsImageRenderer(size: CGSize(width: 20, height: 40)).image { ctx in
            UIColor.red.setFill(); ctx.fill(CGRect(x: 0, y: 0, width: 20, height: 40))
        }
        let item = try center.save(screenshot: image, annotated: image, category: .design, note: "Tone chip is too small",
                                   context: ["screen.tab": "vocab"])
        defer { center.delete(item) }
        #expect(FileManager.default.fileExists(atPath: item.annotatedURL.path))
        let markdown = try String(contentsOf: item.markdownURL, encoding: .utf8)
        #expect(markdown.contains("Tone chip is too small"))
        #expect(markdown.contains("- screen.tab: vocab"))
        #expect(center.items.contains(item))
    }
}
