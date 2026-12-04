import Foundation
import FoundationModels
import Synchronization

/// A `LanguageModel` that plays canned replies in order, one per turn, and records each request's transcript,
/// so chat tests run without Apple Intelligence. A reply given as several pieces streams as several snapshots.
struct ScriptedModel: LanguageModel {
    final class Log: Sendable {
        private let storage = Mutex<[Transcript]>([])
        func append(_ transcript: Transcript) { storage.withLock { $0.append(transcript) } }
        var transcripts: [Transcript] { storage.withLock { $0 } }
    }

    let replies: [[String]]
    let log = Log()
    private let identity = UUID()

    init(_ replies: [[String]]) { self.replies = replies }

    /// The transcript each request was given, in order.
    var requests: [Transcript] { log.transcripts }

    var capabilities: LanguageModelCapabilities { LanguageModelCapabilities([.toolCalling, .guidedGeneration, .vision]) }
    var executorConfiguration: UUID { identity }

    struct Executor: LanguageModelExecutor {
        typealias Model = ScriptedModel
        init(configuration: UUID) {}

        func respond(
            to request: LanguageModelExecutorGenerationRequest,
            model: ScriptedModel,
            streamingInto channel: LanguageModelExecutorGenerationChannel
        ) async throws {
            model.log.append(request.transcript)
            let turn = request.transcript.filter { if case .response = $0 { true } else { false } }.count
            let entryID = UUID().uuidString
            for piece in model.replies[turn] {
                await channel.send(.response(entryID: entryID, action: .appendText(piece, tokenCount: 0)))
            }
        }
    }
}

extension Transcript {
    /// The text of every prompt, in order.
    var promptTexts: [String] {
        compactMap { entry in
            guard case .prompt(let prompt) = entry else { return nil }
            return prompt.segments.map { if case .text(let text) = $0 { text.content } else { "" } }.joined()
        }
    }

    /// The text of every reply, in order.
    var replyTexts: [String] {
        compactMap { entry in
            guard case .response(let response) = entry else { return nil }
            return response.segments.map { if case .text(let text) = $0 { text.content } else { "" } }.joined()
        }
    }

    /// How many images the prompts carried.
    var promptImageCount: Int {
        reduce(0) { count, entry in
            guard case .prompt(let prompt) = entry else { return count }
            return count + prompt.segments.filter { if case .text = $0 { false } else { true } }.count
        }
    }
}

func collect<T>(_ stream: AsyncThrowingStream<T, any Error>) async throws -> [T] {
    var all: [T] = []
    for try await value in stream { all.append(value) }
    return all
}
