import Foundation
import MCP

/// The Contour Lab MCP server: the spec header's tools, served from the handlers in `Tools`.
public struct ContourLabServer: Sendable {
    public let spec: ServerSpec

    public init(spec: ServerSpec) {
        self.spec = spec
    }

    public static func bundled() throws -> ContourLabServer {
        ContourLabServer(spec: try ServerSpec.bundled())
    }

    /// The tool names that have a handler. A test keeps this equal to the spec's tool names.
    public static var handlerNames: Set<String> { Set(Tools.handlers.keys) }

    /// The tools exactly as the spec declares them.
    public var tools: [Tool] {
        spec.tools.map { tool in
            Tool(
                name: tool.name,
                description: tool.description,
                inputSchema: tool.input,
                title: tool.title,
                annotations: [.readOnly, .idempotent, .closedWorld],
                outputSchema: tool.output
            )
        }
    }

    /// Runs one tool call. A bad call becomes a failed result a model can read and retry; only an
    /// unknown tool name is a protocol error.
    public func call(_ name: String, arguments: [String: Value]?) throws -> CallTool.Result {
        guard let tool = spec.tools.first(where: { $0.name == name }), let handler = Tools.handlers[name] else {
            throw MCPError.invalidParams("Unknown tool: \(name)")
        }
        let arguments = arguments ?? [:]
        let problems = SchemaCheck.problems(.object(arguments), against: tool.input)
        guard problems.isEmpty else {
            return ToolError(.invalidArguments, problems.joined(separator: "; ")).result(tool: name)
        }
        do {
            let output = try handler(arguments)
            return CallTool.Result(
                content: output.leading + [.text(Json.text(output.structured))],
                structuredContent: output.structured
            )
        } catch let error as ToolError {
            return error.result(tool: name)
        } catch {
            return ToolError(.analysisFailed, "\(error)").result(tool: name)
        }
    }

    /// Serves MCP on standard input and output until the client closes it.
    public func run() async throws {
        let server = Server(name: spec.serverName, version: spec.version)
        let tools = tools
        await server.setHandler(for: ListTools.self) { _, _ in ListTools.Result(tools: tools) }
        await server.setHandler(for: CallTool.self) { parameters, _ in
            try self.call(parameters.name, arguments: parameters.arguments)
        }
        try await server.start(transport: StdioTransport())
        try await server.waitUntilFinished()
    }
}
