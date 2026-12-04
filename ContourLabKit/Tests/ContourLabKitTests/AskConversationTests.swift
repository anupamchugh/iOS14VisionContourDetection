import FoundationModels
import Testing
@testable import ContourLabKit

/// The Ask chat with a scripted model: runs anywhere, no Apple Intelligence needed.
@MainActor
struct AskConversationTests {
    private func session(_ model: ScriptedModel) throws -> AskSession {
        AskSession(model: model, image: try ContourCounterTests.coins(), tools: [])
    }

    @Test func secondQuestionSeesTheFirstTurn() async throws {
        let model = ScriptedModel([["They look like coins."], ["Mostly copper."]])
        let chat = try session(model)
        let session = chat.session

        _ = try await collect(chat.ask("What are these?"))
        let second = try await collect(chat.ask("What are they made of?"))

        #expect(chat.session === session)
        #expect(model.requests.count == 2)
        #expect(model.requests[1].promptTexts == ["What are these?", "What are they made of?"])
        #expect(model.requests[1].replyTexts == ["They look like coins."])
        #expect(second.last?.answer == "Mostly copper.")
        // The photo goes with the first question only.
        #expect(model.requests[1].promptImageCount == 1)
    }

    @Test func repliesStreamAndADigitDropsTheRest() async throws {
        let chat = try session(ScriptedModel([["They are ", "round coins."], ["There are ", "7 of them", " in all."]]))

        let first = try await collect(chat.ask("What are these?"))
        #expect(first.last?.answer == "They are round coins.")
        // Each snapshot is the reply so far, never a bare piece.
        #expect(zip(first, first.dropFirst()).allSatisfy { ($1.answer ?? "").hasPrefix($0.answer ?? "") })

        let second = try await collect(chat.ask("How many?"))
        // However the pieces arrive, no shown snapshot holds a digit, and the finished reply is dropped.
        #expect(second.compactMap(\.answer).allSatisfy { $0.rangeOfCharacter(from: .decimalDigits) == nil })
        #expect(second.last?.answer == nil)
    }

    @Test func resetStartsANewTopicAndResendsThePhoto() async throws {
        let model = ScriptedModel([["Coins."], ["A table."]])
        let chat = try session(model)

        _ = try await collect(chat.ask("What are these?"))
        chat.reset()
        _ = try await collect(chat.ask("What is under them?"))

        #expect(model.requests[1].promptTexts == ["What is under them?"])
        #expect(model.requests[1].contains { if case .instructions = $0 { true } else { false } })
        #expect(model.requests[1].promptImageCount == 1)
    }
}
