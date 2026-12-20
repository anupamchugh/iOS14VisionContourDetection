import CoreGraphics
import Foundation

/// Fewer points for a closed outline, within a distance of the original.
///
/// Vision's outlines follow every pixel step. A path for drawing, for shape fitting or for a vector
/// file needs far fewer points: Douglas–Peucker keeps the points that bend the outline and drops
/// those within `tolerance` of the straight line between their neighbours.
public enum PathSimplifier {
    /// The ring without the point that repeats its start. Points are in any one unit, so give
    /// `tolerance` in that unit; for a photo's outline, convert to pixels first so x and y match.
    public static func simplifyingClosed(_ ring: [CGPoint], tolerance: Double) -> [CGPoint] {
        var points = ring
        if points.count > 1, points.first == points.last { points.removeLast() }
        guard points.count > 3, tolerance > 0 else { return points }

        // A closed ring has no ends, so cut it where it is farthest from its first point.
        let far = points.indices.max { distance(points[0], points[$0]) < distance(points[0], points[$1]) } ?? 0
        let first = simplifyingOpen(Array(points[0...far]), tolerance: tolerance)
        let second = simplifyingOpen(Array(points[far...] + [points[0]]), tolerance: tolerance)
        return first + second.dropFirst().dropLast()
    }

    /// An SVG path for the ring: `M x y L x y … Z`, rounded to `decimals` places.
    public static func svgPath(_ ring: [CGPoint], decimals: Int = 4) -> String {
        guard let first = ring.first else { return "" }
        func number(_ value: CGFloat) -> String { String(format: "%.\(decimals)f", Double(value)) }
        let lines = ring.dropFirst().map { "L\(number($0.x)) \(number($0.y))" }
        return (["M\(number(first.x)) \(number(first.y))"] + lines + ["Z"]).joined(separator: " ")
    }

    private static func simplifyingOpen(_ points: [CGPoint], tolerance: Double) -> [CGPoint] {
        guard points.count > 2, let start = points.first, let end = points.last else { return points }
        var worst = 0.0, worstIndex = 0
        for index in 1..<(points.count - 1) {
            let offset = distance(from: points[index], toSegment: start, end)
            if offset > worst { worst = offset; worstIndex = index }
        }
        guard worst > tolerance else { return [start, end] }
        let head = simplifyingOpen(Array(points[0...worstIndex]), tolerance: tolerance)
        let tail = simplifyingOpen(Array(points[worstIndex...]), tolerance: tolerance)
        return head + tail.dropFirst()
    }

    private static func distance(_ a: CGPoint, _ b: CGPoint) -> Double {
        Double(hypot(a.x - b.x, a.y - b.y))
    }

    private static func distance(from point: CGPoint, toSegment a: CGPoint, _ b: CGPoint) -> Double {
        let dx = Double(b.x - a.x), dy = Double(b.y - a.y)
        let lengthSquared = dx * dx + dy * dy
        guard lengthSquared > 0 else { return distance(point, a) }
        let t = min(1, max(0, (Double(point.x - a.x) * dx + Double(point.y - a.y) * dy) / lengthSquared))
        return distance(point, CGPoint(x: Double(a.x) + t * dx, y: Double(a.y) + t * dy))
    }
}
