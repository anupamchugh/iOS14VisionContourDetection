import CoreGraphics
import Foundation
import ImageIO
import MCP
import System
import Testing
@testable import ContourLabKit
@testable import ContourLabMCP

/// Keeps `contourlab-mcp` in step with `docs/specs/contourlab-mcp.md`: the tools, the error codes, the
/// types each tool names and the shape of every result come from the spec's header.
struct MCPServerTests {
    static let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    static let specURL = root.appendingPathComponent("docs/specs/contourlab-mcp.md")
    static let coins = root.appendingPathComponent("docs/coins-original.jpg").path
    static let shapes = root.appendingPathComponent("docs/shapes-as-round.png").path

    static func server() throws -> ContourLabServer {
        ContourLabServer(spec: try ServerSpec.parse(markdown: String(contentsOf: specURL, encoding: .utf8)))
    }

    /// Calls a tool and checks that a good result conforms to the output schema in the spec.
    static func call(_ name: String, _ arguments: [String: Value], sourceLocation: SourceLocation = #_sourceLocation) throws -> CallTool.Result {
        let server = try server()
        let result = try server.call(name, arguments: arguments)
        if result.isError == false {
            let schema = try #require(server.spec.tools.first { $0.name == name }).output
            let structured = try #require(result.structuredContent, sourceLocation: sourceLocation)
            #expect(SchemaCheck.problems(structured, against: schema) == [], "\(name) result breaks its output schema", sourceLocation: sourceLocation)
        }
        return result
    }

    static func errorCode(_ result: CallTool.Result) -> String? {
        guard result.isError == true, result.structuredContent == nil,
              let text = result.content.compactMap(\.textValue).first,
              let data = text.data(using: .utf8),
              let body = try? JSONDecoder().decode(Value.self, from: data) else { return nil }
        return body.objectValue?["error"]?.objectValue?["code"]?.stringValue
    }

    /// A six-petal flower, fully drawn in code: ellipses turned around one centre on a plain background.
    static func flower(petals: Int = 6) -> CGImage {
        let context = CGContext(
            data: nil, width: 900, height: 700, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        context.setFillColor(CGColor(srgbRed: 0.93, green: 0.93, blue: 0.9, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 900, height: 700))
        context.setFillColor(CGColor(srgbRed: 0.85, green: 0.25, blue: 0.4, alpha: 1))
        for index in 0..<petals {
            context.saveGState()
            context.translateBy(x: 450, y: 350)
            context.rotate(by: Double(index) * 2 * .pi / Double(petals))
            context.fillEllipse(in: CGRect(x: 0, y: -45, width: 260, height: 90))
            context.restoreGState()
        }
        return context.makeImage()!
    }

    static func base64(_ image: CGImage) -> String { ImageInput.png(image)!.base64EncodedString() }

    // MARK: The spec and the server stay in step

    @Test func serverServesTheSpecsToolsAndSchemas() throws {
        let spec = try Self.server().spec
        #expect(spec.tools.map(\.name) == ["count_round_objects", "measure_shapes", "board_outline", "trace_contours", "foreground_mask"])
        #expect(ContourLabServer.handlerNames == Set(spec.tools.map(\.name)), "every tool in the spec needs a handler and every handler a tool")

        let served = Self.serverTools(spec)
        #expect(served.map(\.name) == spec.tools.map(\.name))
        for (tool, declared) in zip(served, spec.tools) {
            #expect(tool.inputSchema == declared.input)
            #expect(tool.outputSchema == declared.output)
            #expect(tool.annotations.readOnlyHint == true, "\(tool.name) must be read-only")
        }
    }

    static func serverTools(_ spec: ServerSpec) -> [Tool] { ContourLabServer(spec: spec).tools }

    @Test func theBundledSpecIsTheDocsSpec() throws {
        #expect(try ServerSpec.bundled() == Self.server().spec)
    }

    @Test func errorCodesInTheSpecAreTheSwiftEnum() throws {
        #expect(Set(try Self.server().spec.errorCodes) == Set(ToolError.Code.allCases.map(\.rawValue)))
    }

    @Test func everyTypeTheSpecNamesIsDeclaredInTheKit() throws {
        let sources = Self.root.appendingPathComponent("ContourLabKit/Sources/ContourLabKit")
        let files = try FileManager.default.contentsOfDirectory(at: sources, includingPropertiesForKeys: nil).filter { $0.pathExtension == "swift" }
        let code = try files.map { try String(contentsOf: $0, encoding: .utf8) }.joined(separator: "\n")
        for tool in try Self.server().spec.tools {
            #expect(!tool.mapsTo.isEmpty, "\(tool.name) names no type")
            for type in tool.mapsTo {
                let declared = code.contains(try Regex("(struct|enum|class|actor|protocol) \(type)\\b"))
                #expect(declared, "\(tool.name) maps to \(type), which ContourLabKit doesn't declare")
            }
        }
    }

    @Test func everySchemaUsesOnlyKeywordsTheCheckerKnows() throws {
        for tool in try Self.server().spec.tools {
            #expect(SchemaCheck.vocabularyProblems(tool.input) == [], "\(tool.name) input")
            #expect(SchemaCheck.vocabularyProblems(tool.output) == [], "\(tool.name) output")
        }
    }

    @Test func theSchemaCheckerRefusesWhatItDoesNotUnderstand() {
        let schema: Value = ["type": "object", "oneOf": [["required": ["a"]]]]
        #expect(!SchemaCheck.problems(["a": 1], against: schema).isEmpty)
        let strict: Value = ["type": "object", "properties": ["n": ["type": "integer", "minimum": 1]], "required": ["n"], "additionalProperties": false]
        #expect(SchemaCheck.problems(["n": 2], against: strict).isEmpty)
        #expect(SchemaCheck.problems(["n": 0], against: strict).count == 1)
        #expect(SchemaCheck.problems(["n": 1.5], against: strict).count == 1)
        #expect(SchemaCheck.problems(["n": 2, "x": 1], against: strict).count == 1)
        #expect(SchemaCheck.problems([:], against: strict).count == 1)
    }

    // MARK: The tools

    @Test func countsFiftyOneCoins() throws {
        let result = try Self.call("count_round_objects", ["image_path": .string(Self.coins)])
        #expect(result.isError != true)
        let output = try #require(result.structuredContent?.objectValue)
        #expect(output["count"]?.intValue == 51)
        #expect(output["circles"]?.arrayValue?.count == 51)
        // The server sees the photo as the app does, so its sentence is the app's sentence.
        let source = try #require(CGImageSourceCreateWithURL(URL(fileURLWithPath: Self.coins) as CFURL, nil))
        let direct = try ContourCounter().count(in: try #require(CGImageSourceCreateImageAtIndex(source, 0, nil)))
        #expect(output["summary"]?.stringValue == direct.summary.sentence)
        #expect(output["groups"]?.arrayValue?.compactMap { $0.objectValue?["count"]?.intValue } == direct.groups.map(\.count))
        // A circle's centre lies inside the photo and its radius is a coin's, not a speck.
        let size = try #require(output["image"]?.objectValue)
        let width = try #require(size["width"]?.numberValue), height = try #require(size["height"]?.numberValue)
        for circle in output["circles"]?.arrayValue ?? [] {
            let centre = try #require(circle.objectValue?["centre"]?.objectValue)
            #expect((0...width).contains(try #require(centre["x"]?.numberValue)))
            #expect((0...height).contains(try #require(centre["y"]?.numberValue)))
            #expect(try #require(circle.objectValue?["radius"]?.numberValue) > 10)
        }
    }

    /// `docs/shapes-as-round.png` is a screenshot of the app, so the page around its photo panel (the
    /// title, the tabs, the 37) would be measured as objects. This is the panel, trimmed inside its edge.
    static func shapesPhoto() throws -> String {
        let source = try #require(CGImageSourceCreateWithURL(URL(fileURLWithPath: shapes) as CFURL, nil))
        let screenshot = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
        let panel = try #require(screenshot.cropping(to: CGRect(x: 30, y: 358, width: 448, height: 294)))
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("shapes-photo-\(UUID().uuidString).png")
        try #require(ImageInput.png(panel)).write(to: url)
        return url.path
    }

    @Test func measuresSevenObjects() throws {
        let path = try Self.shapesPhoto()
        defer { try? FileManager.default.removeItem(atPath: path) }
        let result = try Self.call("measure_shapes", ["image_path": .string(path)])
        #expect(result.isError != true)
        let output = try #require(result.structuredContent?.objectValue)
        #expect(output["count"]?.intValue == 7)
        let counts = try #require(output["class_counts"]?.objectValue)
        #expect(counts.values.compactMap(\.intValue).reduce(0, +) == 7)
        for object in output["objects"]?.arrayValue ?? [] {
            let fields = try #require(object.objectValue)
            #expect(try #require(fields["length"]?.numberValue) >= (fields["width"]?.numberValue ?? .infinity))
        }
    }

    @Test func aReferenceCoinGivesCentimetres() throws {
        let image = ShapeCounterTests.canvas { context in
            context.fillEllipse(in: CGRect(x: 100, y: 200, width: 200, height: 200))
            ShapeCounterTests.bar(context, x: 560, y: 300, length: 300, width: 40, degrees: 0)
        }
        let first = try Self.call("measure_shapes", ["image_base64": .string(Self.base64(image))])
        let objects = try #require(first.structuredContent?.objectValue?["objects"]?.arrayValue)
        let coin = try #require(objects.first { $0.objectValue?["class"]?.stringValue == "round" }?.objectValue?["id"]?.intValue)

        // The disc is 200 px across and stands for a 2 € coin (25.75 mm): the bar's 300 px is 38.6 mm.
        let scaled = try Self.call("measure_shapes", [
            "image_base64": .string(Self.base64(image)),
            "reference": ["object_id": .int(coin), "coin": "euro2"]
        ])
        let bar = try #require(scaled.structuredContent?.objectValue?["objects"]?.arrayValue?.first { $0.objectValue?["class"]?.stringValue == "long" })
        let length = try #require(bar.objectValue?["length_cm"]?.numberValue)
        #expect(abs(length - 3.86) < 0.15)
    }

    @Test func tracesClosedPetalPaths() throws {
        let flower = Self.flower()
        let result = try Self.call("trace_contours", ["image_base64": .string(Self.base64(flower))])
        #expect(result.isError != true)
        let output = try #require(result.structuredContent?.objectValue)
        let contours = try #require(output["contours"]?.arrayValue)
        #expect(contours.count == 1)
        let outline = try #require(contours.first?.objectValue)
        #expect(outline["closed"]?.boolValue == true)
        let points = try #require(outline["points"]?.arrayValue)
        #expect(points.count >= 12, "six petals need at least a tip and a notch each")
        #expect(points.first != points.last, "a closed path does not repeat its first point")
        let path = try #require(outline["svg_path"]?.stringValue)
        #expect(path.hasPrefix("M") && path.hasSuffix("Z"))
        #expect(path.components(separatedBy: "L").count - 1 == points.count - 1)
        let centroid = try #require(outline["centroid"]?.objectValue)
        #expect(abs(try #require(centroid["x"]?.numberValue) - 0.5) < 0.01)
        #expect(abs(try #require(centroid["y"]?.numberValue) - 0.5) < 0.01)
        // The petals are drawn in sRGB (0.85, 0.25, 0.4), which is #D94066. The outline's edge blends in a
        // little of the background, so allow a few steps either way.
        let colour = try #require(outline["mean_colour"]?.stringValue)
        #expect(colour.count == 7 && colour.hasPrefix("#"))
        let channels = stride(from: 1, to: 7, by: 2).compactMap { Int(colour.dropFirst($0).prefix(2), radix: 16) }
        #expect(zip(channels, [0xD9, 0x40, 0x66]).allSatisfy { abs($0 - $1) <= 8 }, "\(colour) is not close to #D94066")
    }

    @Test func aLooserToleranceKeepsFewerPoints() throws {
        let image = Value.string(Self.base64(Self.flower()))
        func pointCount(_ tolerance: Double) throws -> Int {
            let result = try Self.call("trace_contours", ["image_base64": image, "tolerance": .double(tolerance)])
            return try #require(result.structuredContent?.objectValue?["contours"]?.arrayValue?.first?.objectValue?["points"]?.arrayValue?.count)
        }
        let exact = try pointCount(0), loose = try pointCount(0.02)
        #expect(loose >= 12 && loose < exact / 4)
    }

    @Test func cutsTheSubjectsOutOnATransparentBackground() throws {
        let result = try Self.call("foreground_mask", ["image_base64": .string(Self.base64(ForegroundMaskTests.stripes()))])
        #expect(result.isError != true)
        let png = try #require(result.content.compactMap { block -> Data? in
            if case .image(let data, "image/png", _, _) = block { return data }
            return nil
        }.first)
        let output = try #require(result.structuredContent?.objectValue)
        #expect(output["png"]?.objectValue?["bytes"]?.intValue == png.count)
        // Two shapes cover about a fifth of the photo; the rest of the PNG is transparent.
        let opaque = try #require(output["opaque_fraction"]?.numberValue)
        #expect(opaque > 0.08 && opaque < 0.35)
        #expect(png.starts(with: [0x89, 0x50, 0x4E, 0x47]))
    }

    @Test func measuresABoardFromItsTypedLength() throws {
        let image = BoardOutlineTests.floor(width: 1200, height: 700) {
            SyntheticBoard.shortboard.draw(in: $0, x: 600, y: 350, pixelsPerInch: 12, degrees: 180)
        }
        let result = try Self.call("board_outline", ["image_base64": .string(Self.base64(image)), "length": "6'2\""])
        #expect(result.isError != true)
        let output = try #require(result.structuredContent?.objectValue)
        #expect(abs(try #require(output["wide_width_mm"]?.numberValue) / 25.4 - 19.25) < 0.25)
        #expect(output["formatted"]?.objectValue?["length"]?.stringValue == "6'2\"")
        #expect(output["half_curve"]?.arrayValue?.count == 61)
    }

    // MARK: Refusals

    @Test func everyToolRefusesAMissingFileWithATypedError() throws {
        let missing: Value = "/nonexistent/folder/flower.jpg"
        for tool in try Self.server().spec.tools {
            var arguments: [String: Value] = ["image_path": missing]
            if tool.name == "board_outline" { arguments["length"] = "6'2\"" }
            let result = try Self.call(tool.name, arguments)
            #expect(result.isError == true, "\(tool.name) accepted a missing file")
            #expect(Self.errorCode(result) == "file_not_found", "\(tool.name) gave \(String(describing: Self.errorCode(result)))")
        }
    }

    @Test func refusesBadInputWithATypedError() throws {
        let picture: Value = .string(Self.base64(Self.flower()))
        #expect(Self.errorCode(try Self.call("trace_contours", [:])) == "invalid_arguments")
        #expect(Self.errorCode(try Self.call("trace_contours", ["image_path": .string(Self.coins), "image_base64": picture])) == "invalid_arguments")
        #expect(Self.errorCode(try Self.call("trace_contours", ["image_base64": picture, "colour": "red"])) == "invalid_arguments")
        #expect(Self.errorCode(try Self.call("trace_contours", ["image_base64": picture, "tolerance": 2])) == "invalid_arguments")
        #expect(Self.errorCode(try Self.call("trace_contours", ["image_base64": "not base64 !!"])) == "invalid_base64")
        #expect(Self.errorCode(try Self.call("trace_contours", ["image_base64": "aGVsbG8="])) == "unreadable_image")
        #expect(Self.errorCode(try Self.call("board_outline", ["image_base64": picture])) == "invalid_arguments")
        #expect(Self.errorCode(try Self.call("board_outline", ["image_base64": picture, "length": "6'2\"", "length_mm": 1880])) == "invalid_arguments")
        #expect(Self.errorCode(try Self.call("board_outline", ["image_base64": picture, "length_mm": 400])) == "board_too_short")
        #expect(Self.errorCode(try Self.call("measure_shapes", ["image_base64": picture, "reference": ["object_id": 9, "coin": "euro1"]])) == "invalid_arguments")
    }

    @Test func anUnknownToolIsAProtocolError() throws {
        #expect(throws: MCPError.self) { try Self.server().call("rate_my_board", arguments: [:]) }
    }

    // MARK: The built executable

    /// Starts `contourlab-mcp` as a client does, over stdio, and asks it the two things that matter.
    @Test func aClientOverStdioSeesTheSpecsToolsAndCountsTheCoins() async throws {
        // SwiftPM builds the executable beside the test bundle; walk up from the test resources to find it.
        var folder = Bundle.module.bundleURL
        var executable = folder.appendingPathComponent("contourlab-mcp")
        while !FileManager.default.isExecutableFile(atPath: executable.path), folder.path != "/" {
            folder = folder.deletingLastPathComponent()
            executable = folder.appendingPathComponent("contourlab-mcp")
        }
        try #require(FileManager.default.isExecutableFile(atPath: executable.path), "run `swift build` so contourlab-mcp exists")

        let toServer = Pipe(), fromServer = Pipe()
        let process = Process()
        process.executableURL = executable
        process.standardInput = toServer
        process.standardOutput = fromServer
        try process.run()
        let client = Client(name: "contourlab-tests", version: "1.0.0")
        try await client.connect(transport: StdioTransport(
            input: FileDescriptor(rawValue: fromServer.fileHandleForReading.fileDescriptor),
            output: FileDescriptor(rawValue: toServer.fileHandleForWriting.fileDescriptor)
        ))

        let spec = try Self.server().spec
        let tools = try await client.listTools().tools
        #expect(tools.map(\.name) == spec.tools.map(\.name))
        #expect(tools.map(\.inputSchema) == spec.tools.map(\.input))
        #expect(tools.map(\.outputSchema) == spec.tools.map(\.output))

        let result = try await client.callTool(name: "count_round_objects", arguments: ["image_path": .string(Self.coins)])
        #expect(result.isError != true)
        #expect(result.structuredContent?.objectValue?["count"]?.intValue == 51)

        await client.disconnect()
        try toServer.fileHandleForWriting.close()
        process.waitUntilExit()
    }
}
