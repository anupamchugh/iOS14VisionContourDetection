import ContourLabKit
import SwiftUI

/// What one result screen hands the Ask sheet: the photo and the read-only facts the chat's tools return.
struct AskContext {
    let title: String
    let image: CGImage
    let tools: [FactTool]

    static func coins(image: CGImage, result: CountResult) -> AskContext {
        let names = SizeGroupNames.names(count: result.groups.count)
        let groups = result.groups.enumerated().map { index, group in
            let diameter = group.map(\.diameter).reduce(0, +) / Double(max(group.count, 1))
            return "\(names[index]): \(group.count) objects about \(Int(diameter)) photo pixels wide"
        }
        return AskContext(
            title: "Ask about this photo",
            image: image,
            tools: [
                FactTool(name: "countSummary", label: "count summary", description: "Reads what Vision counted in the photo.", facts: result.summary.sentence),
                FactTool(name: "sizeGroups", label: "size groups", description: "Reads the size groups Vision sorted the round objects into, smallest first.", facts: groups.joined(separator: "\n"))
            ]
        )
    }

    static func shapes(image: CGImage, result: ShapeResult, kind: Sample, scale: ReferenceScale?) -> AskContext {
        let unit = scale == nil ? "photo pixels" : "millimetres"
        let rows = result.shapes.map { shape in
            let length = scale?.millimetres(shape.length) ?? shape.length
            let width = scale?.millimetres(shape.width) ?? shape.width
            return "Object \(shape.id + 1): \(shape.kind.rawValue), \(Int(length)) long and \(Int(width)) wide in \(unit), roundness \(String(format: "%.2f", shape.roundness))"
        }
        let noun = kind == .leaves ? "leaves and other objects" : "objects"
        return AskContext(
            title: kind == .leaves ? "Ask about these leaves" : "Ask about these objects",
            image: image,
            tools: [
                FactTool(name: "countSummary", label: "count summary", description: "Reads what Vision counted and how it sorted the shapes.", facts: result.summary.sentence),
                FactTool(name: "objectTable", label: "object table", description: "Reads each numbered object's shape, length, width and roundness.", facts: rows.joined(separator: "\n"))
            ]
        )
    }

    static func board(image: CGImage, outline: BoardOutline) -> AskContext {
        let widths = [
            "Length: \(BoardUnits.text(outline.length))",
            "Wide point: \(BoardUnits.text(outline.wideWidth)), \(BoardReport(outline: outline).widePointPlace)",
            "Nose width 12 inches in: \(BoardUnits.text(outline.noseWidth))",
            "Tail width 12 inches in: \(BoardUnits.text(outline.tailWidth))"
        ]
        return AskContext(
            title: "Ask about this board",
            image: image,
            tools: [
                FactTool(name: "boardWidths", label: "board widths", description: "Reads the board's length and widths that Vision measured.", facts: widths.joined(separator: "\n")),
                FactTool(name: "howMeasured", label: "how it was measured", description: "Explains how the outline was measured and what one photo can't tell.", facts: "Traced from one photo taken from straight above and scaled from the length the person typed. Thickness, rocker and volume need a side view.")
            ]
        )
    }
}

struct AskSheet: View {
    let context: AskContext
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    ChatView(context: context)
                }
                .padding(16)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Theme.background)
            .navigationTitle(context.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
        .preferredColorScheme(.dark)
        .tint(Theme.accent)
    }
}

/// A chat with the on-device model. It can read what Vision found through the tools, and describes;
/// any reply with a digit in it is dropped, so every number on screen comes from Vision.
struct ChatView: View {
    let context: AskContext
    @State private var chat: Chat?
    @State private var draft = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 6) {
                ForEach(context.tools.map(\.label) + ["the photo"], id: \.self) { label in
                    Text(label)
                        .font(.caption)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .overlay { Capsule().stroke(Theme.stroke) }
                        .foregroundStyle(Theme.secondary)
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("The model can read: \(context.tools.map(\.label).joined(separator: ", ")) and the photo")
            if let chat {
                ForEach(chat.lines) { line in LineView(line: line) }
                if let streaming = chat.streaming, !streaming.isEmpty {
                    LineView(line: Chat.Line(kind: .answer, text: streaming))
                } else if chat.isThinking {
                    ProgressView().frame(maxWidth: .infinity, alignment: .leading)
                }
                if !chat.lines.isEmpty {
                    Button("New topic", systemImage: "arrow.counterclockwise", action: chat.newTopic)
                        .font(.subheadline)
                        .disabled(chat.isThinking)
                }
                HStack(spacing: 10) {
                    TextField("Ask what they are, or what's on them", text: $draft)
                        .padding(.horizontal, 18)
                        .frame(height: 48)
                        .background(Theme.card, in: .capsule)
                        .overlay { Capsule().stroke(Theme.stroke) }
                        .onSubmit(send)
                        .accessibilityLabel("Ask")
                    Button("Send", systemImage: "arrow.up", action: send)
                        .labelStyle(.iconOnly)
                        .font(.headline)
                        .frame(width: 48, height: 48)
                        .background(Theme.accent, in: .circle)
                        .foregroundStyle(Theme.background)
                        .disabled(draft.trimmingCharacters(in: .whitespaces).isEmpty || chat.isThinking)
                }
            } else {
                Text("Apple Intelligence isn't available on this device, so the chat is off. Every number on the result comes from Vision.")
                    .font(.subheadline)
                    .foregroundStyle(Theme.secondary)
            }
        }
        .task {
            // Load the model while the person reads the sheet, not when they press Send.
            chat = Chat(context: context)
            chat?.prewarm()
        }
    }

    private func send() {
        let question = draft.trimmingCharacters(in: .whitespaces)
        guard !question.isEmpty, let chat, !chat.isThinking else { return }
        draft = ""
        Task { await chat.ask(question) }
    }
}

private struct LineView: View {
    let line: Chat.Line

    var body: some View {
        switch line.kind {
        case .question:
            Text(line.text)
                .padding(.horizontal, 14).padding(.vertical, 10)
                .background(Color(white: 0.18), in: UnevenRoundedRectangle(topLeadingRadius: 16, bottomLeadingRadius: 16, bottomTrailingRadius: 4, topTrailingRadius: 16))
                .frame(maxWidth: .infinity, alignment: .trailing)
        case .receipt:
            Label(line.text, systemImage: "checkmark")
                .font(.caption)
                .foregroundStyle(Theme.secondary)
        case .answer, .dropped:
            Text(line.text)
                .foregroundStyle(line.kind == .dropped ? Theme.secondary : .primary)
                .padding(.horizontal, 14).padding(.vertical, 12)
                .background(Theme.card, in: UnevenRoundedRectangle(topLeadingRadius: 16, bottomLeadingRadius: 4, bottomTrailingRadius: 16, topTrailingRadius: 16))
                .overlay { UnevenRoundedRectangle(topLeadingRadius: 16, bottomLeadingRadius: 4, bottomTrailingRadius: 16, topTrailingRadius: 16).stroke(Theme.stroke) }
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

@MainActor @Observable
final class Chat {
    struct Line: Identifiable {
        enum Kind { case question, receipt, answer, dropped }
        let id = UUID()
        let kind: Kind
        let text: String
    }

    private(set) var lines: [Line] = []
    private(set) var isThinking = false
    /// The reply so far while it is written; empty once it has a number in it.
    private(set) var streaming: String?
    private let session: AskSession

    /// Nil when Apple Intelligence isn't available.
    init?(context: AskContext) {
        guard let session = AskSession(image: context.image, tools: context.tools) else { return nil }
        self.session = session
    }

    func prewarm() { session.prewarm() }

    /// Clears the chat and the model's memory of it; the next question sends the photo again.
    func newTopic() {
        guard !isThinking else { return }
        session.reset()
        lines = []
    }

    func ask(_ question: String) async {
        lines.append(Line(kind: .question, text: question))
        isThinking = true
        defer { isThinking = false; streaming = nil }
        do {
            var last: AskSession.Reply?
            for try await reply in session.ask(question) {
                last = reply
                streaming = reply.answer ?? ""
            }
            streaming = nil
            guard let reply = last else { throw CancellationError() }
            lines += reply.toolsRead.map { Line(kind: .receipt, text: "Read \($0)") }
            lines.append(reply.answer.map { Line(kind: .answer, text: $0) }
                ?? Line(kind: .dropped, text: "The reply had a number in it, so the app hid it. Every number on this screen comes from Vision."))
        } catch {
            lines.append(Line(kind: .dropped, text: "The on-device model couldn't answer that. Try asking another way."))
        }
    }
}
