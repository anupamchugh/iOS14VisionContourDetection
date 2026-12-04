import CoreGraphics
import FoundationModels

/// A read-only tool: hands the model facts Vision already measured. Nothing it returns is new.
public struct FactTool: Tool {
    public let name: String
    /// What the receipt under a reply says: "Read size groups".
    public let label: String
    public let description: String
    public let facts: String

    public init(name: String, label: String, description: String, facts: String) {
        self.name = name
        self.label = label
        self.description = description
        self.facts = facts
    }

    @Generable
    public struct Arguments {}

    public func call(arguments: Arguments) async throws -> String { facts }
}

/// One chat about one photo with the on-device model. It keeps one session for the whole chat, so each
/// reply sees the earlier turns; it sees the photo once, reads Vision's results through the tools, and
/// describes. A reply with a digit in it comes back as `answer == nil`.
@MainActor
public final class AskSession {
    public struct Reply: Sendable, Equatable {
        /// The labels of the tools the model read for this reply, in order.
        public let toolsRead: [String]
        /// Nil when the reply had a number in it and was dropped.
        public let answer: String?
    }

    public static let instructions = """
        You answer questions about a photo of objects that Apple's Vision framework counted and measured.
        Describe what the objects look like: what they might be, their colour, material and what they lie on.
        Never write a number, a count, a size or a measurement, in digits or in words. When a question needs one,
        say that Vision's figures are shown on the screen. Use the tools to read what Vision found. Keep answers to two sentences.
        """

    /// The one session this chat talks to; ``reset()`` clears its history for a new topic.
    let session: LanguageModelSession
    private let image: CGImage
    private let labels: [String: String]
    private var hasSentPhoto = false

    /// Nil when Apple Intelligence isn't available.
    public convenience init?(image: CGImage, tools: [FactTool]) {
        guard case .available = SystemLanguageModel.default.availability else { return nil }
        self.init(model: SystemLanguageModel.default, image: image, tools: tools)
    }

    init(model: some LanguageModel, image: CGImage, tools: [FactTool]) {
        self.image = image
        labels = Dictionary(uniqueKeysWithValues: tools.map { ($0.name, $0.label) })
        session = LanguageModelSession(model: model, tools: tools, instructions: Self.instructions)
    }

    public var isResponding: Bool { session.isResponding }

    /// Loads the model and caches the instructions. Call it when the chat opens, not right before a question.
    public func prewarm() {
        session.prewarm()
    }

    /// Starts a new topic: clears the history, so the next question sends the photo again.
    public func reset() {
        guard !session.isResponding else { return }
        // Keep the instructions entry: the session was built with them, not with a profile that supplies them.
        session.transcript = Transcript(entries: session.transcript.filter { if case .instructions = $0 { true } else { false } })
        hasSentPhoto = false
    }

    /// Asks `question` in this chat and streams the reply. Each element is the reply so far; once it holds a
    /// digit its `answer` is nil for good. The last element is the finished reply.
    public func ask(_ question: String) -> AsyncThrowingStream<Reply, any Error> {
        let session = session
        let labels = labels
        let before = session.transcript.count
        let stream: LanguageModelSession.ResponseStream<String>
        if hasSentPhoto {
            stream = session.streamResponse(to: question)
        } else {
            let image = image
            stream = session.streamResponse {
                question
                Attachment(image)
            }
            hasSentPhoto = true
        }
        return AsyncThrowingStream { continuation in
            let task = Task { @MainActor in
                do {
                    var dropped = false
                    for try await snapshot in stream {
                        let answer = dropped ? nil : ModelText.withoutNumbers(snapshot.content)
                        // Snapshots grow, so a digit once written stays: the reply stays dropped.
                        if answer == nil, !snapshot.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { dropped = true }
                        continuation.yield(Reply(toolsRead: Self.toolsRead(in: session.transcript.dropFirst(before), labels: labels), answer: answer))
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    private static func toolsRead(in entries: some Sequence<Transcript.Entry>, labels: [String: String]) -> [String] {
        var read: [String] = []
        for entry in entries {
            guard case .toolCalls(let calls) = entry else { continue }
            read += calls.map { labels[$0.toolName] ?? $0.toolName }
        }
        return read
    }
}
