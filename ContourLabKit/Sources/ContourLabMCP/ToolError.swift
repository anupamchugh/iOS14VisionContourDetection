import Foundation
import MCP

/// Why a tool call failed. The codes are the `errors` list in the spec header.
public struct ToolError: Error, Equatable, Sendable {
    public enum Code: String, CaseIterable, Sendable {
        case invalidArguments = "invalid_arguments"
        case fileNotFound = "file_not_found"
        case unreadableImage = "unreadable_image"
        case invalidBase64 = "invalid_base64"
        case modelUnavailable = "model_unavailable"
        case noSubject = "no_subject"
        case noBoard = "no_board"
        case boardTooShort = "board_too_short"
        case analysisFailed = "analysis_failed"
    }

    public let code: Code
    public let message: String

    public init(_ code: Code, _ message: String) {
        self.code = code
        self.message = message
    }

    /// The failed result a client receives: `isError` and one text block, no structured content.
    func result(tool: String) -> CallTool.Result {
        let body: Value = .object(["error": .object([
            "code": .string(code.rawValue), "message": .string(message), "tool": .string(tool)
        ])])
        return CallTool.Result(content: [.text(Json.text(body))], isError: true)
    }
}

enum Json {
    static func text(_ value: Value) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return (try? encoder.encode(value)).map { String(decoding: $0, as: UTF8.self) } ?? "{}"
    }
}
