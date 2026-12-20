import ContourLabKit
import CoreGraphics
import Foundation
import MCP

/// The five tools. Each reads one picture and returns numbers Vision produced.
struct ToolOutput {
    var structured: Value
    /// Content blocks before the JSON text, such as the cut-out PNG.
    var leading: [Tool.Content] = []
}

typealias ToolHandler = @Sendable (_ arguments: [String: Value]) throws -> ToolOutput

enum Tools {
    static let handlers: [String: ToolHandler] = [
        "count_round_objects": countRoundObjects,
        "measure_shapes": measureShapes,
        "board_outline": boardOutline,
        "trace_contours": traceContours,
        "foreground_mask": foregroundMask
    ]

    // MARK: count_round_objects

    @Sendable static func countRoundObjects(_ arguments: [String: Value]) throws -> ToolOutput {
        let image = try ImageInput.load(arguments)
        let result = try analyse { try ContourCounter().count(in: image) }
        let width = Double(image.width), height = Double(image.height)
        let names = SizeGroupNames.names(count: result.groups.count)

        var groupOf: [Int: Int] = [:]
        for (index, group) in result.groups.enumerated() { for object in group { groupOf[object.id] = index } }

        let circles = result.objects.map { object -> Value in
            let box = object.boundingBox
            return .object([
                "id": .int(object.id),
                "centre": .object(["x": Wire.number(box.midX * width), "y": Wire.number(box.midY * height)]),
                "radius": Wire.number(object.diameter / 2),
                "box": Wire.box(box),
                "group": .int(groupOf[object.id] ?? 0)
            ])
        }
        let groups = result.groups.enumerated().map { index, group -> Value in
            .object([
                "index": .int(index), "name": .string(names[index]), "count": .int(group.count),
                "mean_diameter": Wire.number(group.map(\.diameter).reduce(0, +) / Double(group.count))
            ])
        }
        return ToolOutput(structured: .object([
            "count": .int(result.objects.count), "image": Wire.size(of: image),
            "circles": .array(circles), "groups": .array(groups), "summary": .string(result.summary.sentence)
        ]))
    }

    // MARK: measure_shapes

    @Sendable static func measureShapes(_ arguments: [String: Value]) throws -> ToolOutput {
        let image = try ImageInput.load(arguments)
        let counter = try shapeCounter(arguments)
        let result = try analyse(busy: isBusy(arguments)) { try counter.count(in: image) }

        var scale: ReferenceScale?
        var scaleValue: Value?
        if let reference = arguments["reference"]?.objectValue {
            guard let id = reference["object_id"]?.intValue, result.shapes.indices.contains(id) else {
                throw ToolError(.invalidArguments, "reference.object_id must be the id of one of the \(result.shapes.count) objects found.")
            }
            guard let coin = reference["coin"]?.stringValue.flatMap(ReferenceCoin.init(rawValue:)),
                  let found = ReferenceScale(coin: coin, measuredPixels: result.shapes[id].length) else {
                throw ToolError(.invalidArguments, "reference.coin must be one of \(ReferenceCoin.allCases.map(\.rawValue).joined(separator: ", ")).")
            }
            scale = found
            scaleValue = .object([
                "millimetres_per_pixel": Wire.number(found.millimetresPerPixel),
                "coin": .string(coin.rawValue), "object_id": .int(id)
            ])
        }

        let objects = result.shapes.map { shape -> Value in
            var object: [String: Value] = [
                "id": .int(shape.id), "class": .string(shape.kind.rawValue),
                "length": Wire.number(shape.length), "width": Wire.number(shape.width),
                "roundness": Wire.number(shape.roundness), "area": Wire.number(shape.area),
                "box": Wire.box(shape.boundingBox), "length_line": Wire.line(shape.lengthLine)
            ]
            if let scale {
                object["length_cm"] = Wire.number(scale.millimetres(shape.length) / 10)
                object["width_cm"] = Wire.number(scale.millimetres(shape.width) / 10)
            }
            return .object(object)
        }
        var output: [String: Value] = [
            "count": .int(result.shapes.count), "image": Wire.size(of: image), "objects": .array(objects),
            "class_counts": .object(Dictionary(uniqueKeysWithValues: MeasuredShape.Kind.allCases.map {
                ($0.rawValue, .int(result.summary.kinds[$0] ?? 0))
            })),
            "summary": .string(result.summary.sentence)
        ]
        output["scale"] = scaleValue
        return ToolOutput(structured: .object(output))
    }

    // MARK: board_outline

    @Sendable static func boardOutline(_ arguments: [String: Value]) throws -> ToolOutput {
        let lengthText = arguments["length"]?.stringValue, lengthMM = arguments["length_mm"]?.numberValue
        let millimetres: Double
        switch (lengthText, lengthMM) {
        case (nil, nil): throw ToolError(.invalidArguments, "Give length (such as 6'2\") or length_mm.")
        case (.some, .some): throw ToolError(.invalidArguments, "Give length or length_mm, not both.")
        case (let text?, nil):
            guard let parsed = BoardLength.millimetres(from: text) else {
                throw ToolError(.invalidArguments, "Can't read \(text) as a board length. Try 6'2\" or 74\".")
            }
            millimetres = parsed
        case (nil, let value?): millimetres = value
        }

        let image = try ImageInput.load(arguments)
        let counter = try shapeCounter(arguments)
        let swaps = arguments["swap_ends"]?.boolValue ?? false
        let board: BoardOutline
        do {
            board = try analyse(busy: isBusy(arguments)) {
                try BoardOutline(tracing: image, scale: .typedLength(millimetres: millimetres), counter: counter, swapsEnds: swaps)
            }
        } catch BoardOutline.Failure.noBoard {
            throw ToolError(.noBoard, "Nothing in the photo stands out from the floor. Use a plain floor that differs in colour from the board, or background busy.")
        } catch BoardOutline.Failure.tooShort {
            throw ToolError(.boardTooShort, "The length is under 24 inches, so the nose and tail widths can't be measured.")
        } catch BoardOutline.Failure.scaleUnavailable {
            throw ToolError(.analysisFailed, "The scale source isn't available.")
        }

        var output: [String: Value] = [
            "length_mm": Wire.number(board.length),
            "wide_width_mm": Wire.number(board.wideWidth),
            "wide_point_from_centre_mm": Wire.number(board.widePointFromCentre),
            "nose_width_mm": Wire.number(board.noseWidth),
            "tail_width_mm": Wire.number(board.tailWidth),
            "formatted": .object([
                "length": .string(BoardLength.feetAndInches(board.length)),
                "wide_width": .string(BoardLength.inches(board.wideWidth)),
                "nose_width": .string(BoardLength.inches(board.noseWidth)),
                "tail_width": .string(BoardLength.inches(board.tailWidth))
            ]),
            "other_objects": .int(board.otherObjects),
            "half_curve": .array(board.halfCurve.map {
                .object(["from_nose_mm": Wire.number($0.fromNose), "half_width_mm": Wire.number($0.halfWidth)])
            }),
            "outline": .array(board.outline.map(Wire.point)),
            "nose": Wire.point(board.nose), "tail": Wire.point(board.tail),
            "lines": .object([
                "wide": Wire.line(board.wideLine), "nose": Wire.line(board.noseLine), "tail": Wire.line(board.tailLine)
            ])
        ]
        output["note"] = board.otherObjectsNote.map(Value.string)
        return ToolOutput(structured: .object(output))
    }

    // MARK: trace_contours

    @Sendable static func traceContours(_ arguments: [String: Value]) throws -> ToolOutput {
        let image = try ImageInput.load(arguments)
        let tolerance = arguments["tolerance"]?.numberValue ?? 0.004
        var counter = try shapeCounter(arguments)
        counter.minimumAreaFraction = arguments["min_area"]?.numberValue ?? 0.0005
        let result = try analyse(busy: isBusy(arguments)) { try counter.count(in: image) }

        let width = Double(image.width), height = Double(image.height)
        let pixelTolerance = tolerance * max(width, height)
        let traced = result.outlines.compactMap { outline -> (ring: [CGPoint], area: Double)? in
            // Simplify in pixels, so a distance means the same on both axes, then come back to 0...1.
            let pixels = outline.map { CGPoint(x: Double($0.x) * width, y: Double($0.y) * height) }
            let simplified = PathSimplifier.simplifyingClosed(pixels, tolerance: pixelTolerance)
            guard simplified.count >= 3 else { return nil }
            let ring = simplified.map { CGPoint(x: Double($0.x) / width, y: Double($0.y) / height) }
            return (ring, ShapeMetrics(points: simplified).area / (width * height))
        }.sorted { $0.area > $1.area }

        let contours = traced.enumerated().map { index, entry -> Value in
            .object([
                "id": .int(index),
                "closed": .bool(true),
                "points": .array(entry.ring.map { .array([Wire.number(Double($0.x)), Wire.number(Double($0.y))]) }),
                "svg_path": .string(PathSimplifier.svgPath(entry.ring)),
                "area_fraction": Wire.number(min(1, entry.area)),
                "centroid": Wire.point(Outline.centroid(entry.ring)),
                "box": Wire.box(Outline.bounds(entry.ring)),
                "mean_colour": .string(Outline.meanColour(of: entry.ring, in: image))
            ])
        }
        return ToolOutput(structured: .object(["image": Wire.size(of: image), "contours": .array(contours)]))
    }

    // MARK: foreground_mask

    @Sendable static func foregroundMask(_ arguments: [String: Value]) throws -> ToolOutput {
        let image = try ImageInput.load(arguments)
        let cropped = arguments["crop_to_subject"]?.boolValue ?? false
        let cutOut = try analyse(busy: true) { try ForegroundMask().cutOut(image, croppedToSubjects: cropped) }
        guard let cutOut else { throw ToolError(.noSubject, "Vision's subject model found nothing to lift out of this photo.") }
        guard let png = ImageInput.png(cutOut) else { throw ToolError(.analysisFailed, "The cut-out could not be written as a PNG.") }

        let structured: Value = .object([
            "image": Wire.size(of: image),
            "png": .object([
                "width": .int(cutOut.width), "height": .int(cutOut.height),
                "bytes": .int(png.count), "mime_type": .string("image/png")
            ]),
            "cropped": .bool(cropped),
            "opaque_fraction": Wire.number(opaqueFraction(of: cutOut))
        ])
        return ToolOutput(structured: structured, leading: [.image(png, mimeType: "image/png")])
    }

    // MARK: Shared

    private static func isBusy(_ arguments: [String: Value]) -> Bool { arguments["background"]?.stringValue == "busy" }

    private static func shapeCounter(_ arguments: [String: Value]) throws -> ShapeCounter {
        isBusy(arguments) ? ShapeCounter(mask: ForegroundMask()) : ShapeCounter()
    }

    /// Runs a Vision analysis. A failure is `model_unavailable` when the foreground model was in use,
    /// and `analysis_failed` otherwise. Typed failures from the kit pass through.
    private static func analyse<T>(busy: Bool = false, _ work: () throws -> T) throws -> T {
        do {
            return try work()
        } catch let error as ToolError {
            throw error
        } catch let error as BoardOutline.Failure {
            throw error
        } catch {
            if busy {
                throw ToolError(.modelUnavailable, "Vision's foreground model failed: \(error.localizedDescription)")
            }
            throw ToolError(.analysisFailed, "Vision failed: \(error.localizedDescription)")
        }
    }

    private static func opaqueFraction(of image: CGImage) -> Double {
        let width = image.width, height = image.height
        var rgba = [UInt8](repeating: 0, count: width * height * 4)
        let drawn = rgba.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(
                data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drawn else { return 0 }
        var opaque = 0
        for index in stride(from: 3, to: rgba.count, by: 4) where rgba[index] > 127 { opaque += 1 }
        return Double(opaque) / Double(width * height)
    }
}
