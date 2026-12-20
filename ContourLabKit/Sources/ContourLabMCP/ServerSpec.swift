import Foundation
import MCP
import Yams

/// One tool as the spec header declares it.
public struct ToolSpec: Sendable, Equatable {
    public let name: String
    public let title: String
    public let description: String
    public let mapsTo: [String]
    public let needsModel: Bool
    public let input: Value
    public let output: Value
}

/// The YAML header of `docs/specs/contourlab-mcp.md`: the server, its error codes and its tools.
public struct ServerSpec: Sendable, Equatable {
    public enum Failure: Error, Equatable, CustomStringConvertible {
        case missingHeader
        case invalid(String)

        public var description: String {
            switch self {
            case .missingHeader: "the spec has no YAML header between two --- lines"
            case .invalid(let reason): "the spec header is invalid: \(reason)"
            }
        }
    }

    public let id: String
    public let version: String
    public let serverName: String
    public let errorCodes: [String]
    public let tools: [ToolSpec]

    /// The spec bundled with the server. It is the same file as `docs/specs/contourlab-mcp.md`.
    public static func bundled() throws -> ServerSpec {
        guard let url = Bundle.module.url(forResource: "contourlab-mcp", withExtension: "md") else {
            throw Failure.invalid("the spec is missing from the server's resource bundle")
        }
        return try parse(markdown: String(contentsOf: url, encoding: .utf8))
    }

    public static func parse(markdown: String) throws -> ServerSpec {
        let lines = markdown.split(separator: "\n", omittingEmptySubsequences: false)
        guard lines.first == "---", let end = lines.dropFirst().firstIndex(of: "---") else { throw Failure.missingHeader }
        let yaml = lines[1..<end].joined(separator: "\n")
        guard let loaded = try Yams.load(yaml: yaml), let header = Self.value(loaded).objectValue else {
            throw Failure.invalid("the header is not a mapping")
        }

        func text(_ object: [String: Value], _ key: String, in place: String) throws -> String {
            guard let text = object[key]?.stringValue, !text.isEmpty else { throw Failure.invalid("\(place) needs \(key)") }
            return text
        }
        guard let server = header["server"]?.objectValue else { throw Failure.invalid("server is missing") }
        let tools = try (header["tools"]?.arrayValue ?? []).map { entry -> ToolSpec in
            guard let tool = entry.objectValue else { throw Failure.invalid("a tool is not a mapping") }
            let name = try text(tool, "name", in: "a tool")
            guard let input = tool["input"], let output = tool["output"] else {
                throw Failure.invalid("tool \(name) needs input and output schemas")
            }
            return ToolSpec(
                name: name,
                title: try text(tool, "title", in: name),
                description: try text(tool, "description", in: name),
                mapsTo: tool["mapsTo"]?.arrayValue?.compactMap(\.stringValue) ?? [],
                needsModel: tool["needsModel"]?.boolValue ?? false,
                input: input,
                output: output
            )
        }
        guard !tools.isEmpty else { throw Failure.invalid("tools is empty") }
        guard Set(tools.map(\.name)).count == tools.count else { throw Failure.invalid("tool names repeat") }
        return ServerSpec(
            id: try text(header, "id", in: "the header"),
            version: try text(header, "version", in: "the header"),
            serverName: try text(server, "name", in: "server"),
            errorCodes: (header["errors"]?.arrayValue ?? []).compactMap { $0.objectValue?["code"]?.stringValue },
            tools: tools
        )
    }

    private static func value(_ any: Any) -> Value {
        switch any {
        case let bool as Bool: .bool(bool)
        case let int as Int: .int(int)
        case let double as Double: .double(double)
        case let string as String: .string(string)
        case let array as [Any]: .array(array.map(value))
        case let dictionary as [AnyHashable: Any]:
            .object(Dictionary(uniqueKeysWithValues: dictionary.map { ("\($0.key)", value($0.value)) }))
        default: .null
        }
    }
}
