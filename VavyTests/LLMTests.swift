import Foundation
import Testing
@testable import Vavy

@MainActor
struct LLMTests {
    @Test func extractsJSONFromFencedResponse() {
        let text = "Here you go:\n```json\n{\"a\": \"}\", \"b\": [1, {\"c\": 2}]}\n```\nEnjoy!"
        #expect(LLMJSON.extract(text) == "{\"a\": \"}\", \"b\": [1, {\"c\": 2}]}")
        #expect(LLMJSON.extract("no json here") == nil)
    }

    @Test func parsesRoleplayFormat() {
        let reply = TutorPrompts.parseRoleplay("""
        VI: Chào Nam! Bạn khỏe không?
        EN: Hi Nam! How are you?
        FIX: Tên tôi là Nam. — “tên” needs the ngang tone with ê.
        """)
        #expect(reply.vi == "Chào Nam! Bạn khỏe không?")
        #expect(reply.en == "Hi Nam! How are you?")
        #expect(reply.fix?.hasPrefix("Tên tôi là Nam.") == true)
        #expect(!reply.done)
    }

    @Test func parsesNoneFixAndDone() {
        let reply = TutorPrompts.parseRoleplay("VI: Tạm biệt!\nEN: Goodbye!\nFIX: NONE\nDONE")
        #expect(reply.fix == nil)
        #expect(reply.done)
    }

    @Test func unformattedReplyFallsBackToVietnamese() {
        #expect(TutorPrompts.parseRoleplay("Xin chào bạn!").vi == "Xin chào bạn!")
    }

    @Test func flattensHistoryForFoundationModels() {
        let prompt = FoundationModelsClient.prompt(from: [.system("s"), .user("a"), .assistant("b"), .user("c")])
        #expect(prompt.contains("Learner: a"))
        #expect(prompt.contains("You: b"))
        #expect(prompt.hasSuffix("Learner: c"))
        #expect(FoundationModelsClient.prompt(from: [.system("s"), .user("only")]) == "only")
    }

    @Test func slugifiesVietnameseTopics() {
        #expect(LessonGenerator.slug("Ở chợ · At the market") == "o-cho-at-the-market")
        #expect(LessonGenerator.slug("Đi taxi") == "di-taxi")
    }

    @Test func rejectsInvalidBaseURL() async {
        let client = OpenAICompatibleClient(baseURL: "not a url", apiKey: nil, model: "m")
        #expect(await client.availability() != .available)
        let ok = OpenAICompatibleClient(baseURL: "https://api.openai.com/v1/", apiKey: "k", model: "m")
        #expect(await ok.availability() == .available)
    }
}
