import CoreGraphics
import Foundation
import MCP

/// Small helpers that turn Contour Lab's results into the spec's JSON.
enum Wire {
    static func number(_ value: Double) -> Value { .double(value.isFinite ? value : 0) }

    static func point(_ point: CGPoint) -> Value {
        .object(["x": number(Double(point.x)), "y": number(Double(point.y))])
    }

    static func box(_ rect: CGRect) -> Value {
        .object([
            "x": number(Double(rect.minX)), "y": number(Double(rect.minY)),
            "width": number(Double(rect.width)), "height": number(Double(rect.height))
        ])
    }

    static func line(_ line: (start: CGPoint, end: CGPoint)) -> Value {
        .object(["start": point(line.start), "end": point(line.end)])
    }

    static func size(of image: CGImage) -> Value {
        .object(["width": .int(image.width), "height": .int(image.height)])
    }
}

/// Facts about a closed outline in photo pixels.
enum Outline {
    /// The outline's centre of area. Falls back to the average of its points for a sliver.
    static func centroid(_ ring: [CGPoint]) -> CGPoint {
        var twiceArea = 0.0, x = 0.0, y = 0.0
        for index in ring.indices {
            let a = ring[index], b = ring[(index + 1) % ring.count]
            let cross = Double(a.x * b.y - b.x * a.y)
            twiceArea += cross
            x += Double(a.x + b.x) * cross
            y += Double(a.y + b.y) * cross
        }
        guard abs(twiceArea) > 1e-12 else {
            let count = Double(max(ring.count, 1))
            return CGPoint(x: ring.map { Double($0.x) }.reduce(0, +) / count, y: ring.map { Double($0.y) }.reduce(0, +) / count)
        }
        return CGPoint(x: x / (3 * twiceArea), y: y / (3 * twiceArea))
    }

    static func bounds(_ ring: [CGPoint]) -> CGRect {
        let xs = ring.map(\.x), ys = ring.map(\.y)
        guard let minX = xs.min(), let maxX = xs.max(), let minY = ys.min(), let maxY = ys.max() else { return .zero }
        return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }

    /// The average colour of the photo inside a closed outline, as sRGB `#RRGGBB`.
    /// `ring` is 0...1 on both axes, origin at the top left.
    static func meanColour(of ring: [CGPoint], in image: CGImage, maximumDimension: Int = 512) -> String {
        let scale = min(1, Double(maximumDimension) / Double(max(image.width, image.height)))
        let width = max(1, Int(Double(image.width) * scale)), height = max(1, Int(Double(image.height) * scale))
        var rgba = [UInt8](repeating: 0, count: width * height * 4)
        var inside = [UInt8](repeating: 0, count: width * height)
        let drawn = rgba.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(
                data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
            ) else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        let rasterised = inside.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(
                data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue
            ) else { return false }
            context.setFillColor(gray: 1, alpha: 1)
            context.setShouldAntialias(false)
            context.beginPath()
            for (index, point) in ring.enumerated() {
                let p = CGPoint(x: Double(point.x) * Double(width), y: (1 - Double(point.y)) * Double(height))
                index == 0 ? context.move(to: p) : context.addLine(to: p)
            }
            context.closePath()
            context.fillPath()
            return true
        }
        guard drawn, rasterised else { return "#808080" }

        var sum = (0.0, 0.0, 0.0), count = 0.0
        for index in 0..<(width * height) where inside[index] > 127 {
            sum.0 += Double(rgba[index * 4]); sum.1 += Double(rgba[index * 4 + 1]); sum.2 += Double(rgba[index * 4 + 2])
            count += 1
        }
        guard count > 0 else { return "#808080" }
        func hex(_ total: Double) -> String { String(format: "%02X", Int((total / count).rounded())) }
        return "#" + hex(sum.0) + hex(sum.1) + hex(sum.2)
    }
}
