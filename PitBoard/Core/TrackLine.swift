import Foundation

typealias Vector = SIMD2<Double>

extension SIMD2 where Scalar == Double {
    var length: Double { (x * x + y * y).squareRoot() }
}

/// Operations on closed lines: the last point connects to the first one.
enum ClosedLine {
    static func length(_ points: [Vector]) -> Double {
        var total = 0.0
        for i in points.indices { total += (points[(i + 1) % points.count] - points[i]).length }
        return total
    }

    static func evenlySpaced(_ points: [Vector], count: Int) -> [Vector] {
        guard points.count > 1 else { return Array(repeating: points.first ?? .zero, count: count) }
        var distances = [0.0]
        distances.reserveCapacity(points.count + 1)
        for i in points.indices {
            distances.append(distances[i] + (points[(i + 1) % points.count] - points[i]).length)
        }
        let total = distances[points.count]
        var result: [Vector] = []
        result.reserveCapacity(count)
        var i = 0
        for k in 0..<count {
            let wanted = total * Double(k) / Double(count)
            while i < points.count - 1, distances[i + 1] < wanted { i += 1 }
            let step = distances[i + 1] - distances[i]
            let part = step > 0 ? (wanted - distances[i]) / step : 0
            result.append(points[i] + (points[(i + 1) % points.count] - points[i]) * part)
        }
        return result
    }

    /// Centripetal Catmull-Rom through all points: rounds the corners of a polygon without overshooting.
    static func smoothed(_ points: [Vector], step: Double) -> [Vector] {
        let n = points.count
        guard n > 3 else { return points }
        var result: [Vector] = []
        for i in 0..<n {
            let a = points[(i + n - 1) % n], b = points[i], c = points[(i + 1) % n], d = points[(i + 2) % n]
            let length = (c - b).length
            guard length > 0 else { continue }
            let t1 = max((b - a).length.squareRoot(), 0.001)
            let t2 = t1 + length.squareRoot()
            let t3 = t2 + max((d - c).length.squareRoot(), 0.001)
            let pieces = max(2, Int((length / step).rounded(.up)))
            for j in 0..<pieces {
                let t = t1 + (t2 - t1) * Double(j) / Double(pieces)
                let ab = mix(a, b, t / t1)
                let bc = mix(b, c, (t - t1) / (t2 - t1))
                let cd = mix(c, d, (t - t2) / (t3 - t2))
                let abc = mix(ab, bc, t / t2)
                let bcd = mix(bc, cd, (t - t1) / (t3 - t1))
                result.append(mix(abc, bcd, (t - t1) / (t2 - t1)))
            }
        }
        return result
    }

    static func mix(_ a: Vector, _ b: Vector, _ part: Double) -> Vector { a + (b - a) * part }

    static func bounds(_ points: [Vector]) -> CGRect {
        var low = Vector(repeating: .infinity), high = Vector(repeating: -.infinity)
        for point in points {
            low = pointwiseMin(low, point)
            high = pointwiseMax(high, point)
        }
        return CGRect(x: low.x, y: low.y, width: high.x - low.x, height: high.y - low.y)
    }
}

/// A circuit as an evenly spaced line that starts at the start line and runs in racing direction.
/// Metres, turned the way the official map shows it, y pointing down like on the screen.
struct TrackLine: Equatable {
    static let count = 512

    let points: [Vector]
    let length: Double

    /// - Parameters:
    ///   - outline: metres, x to the east and y to the north, from the start line in racing direction
    ///   - rotation: degrees, counterclockwise
    init(outline: [Vector], rotation: Double) {
        let angle = rotation * .pi / 180
        let c = cos(angle), s = sin(angle)
        let turned = outline.map { Vector($0.x * c - $0.y * s, -($0.x * s + $0.y * c)) }
        let smooth = ClosedLine.smoothed(turned, step: 6)
        length = ClosedLine.length(smooth)
        points = ClosedLine.evenlySpaced(smooth, count: Self.count)
    }

    /// The line at the size of `box`, in its middle
    func fitted(in box: CGRect) -> [Vector] {
        let bounds = ClosedLine.bounds(points)
        guard bounds.width > 0, bounds.height > 0 else { return points }
        let scale = Double(min(box.width / bounds.width, box.height / bounds.height))
        let from = Vector(Double(bounds.midX), Double(bounds.midY)), to = Vector(Double(box.midX), Double(box.midY))
        return points.map { to + ($0 - from) * scale }
    }

    /// How sharply the track turns at every point (1 / radius in metres)
    var curvature: [Double] {
        let n = points.count
        var line = points
        for _ in 0..<5 {
            line = line.indices.map { i in (line[(i + n - 1) % n] + line[i] * 2 + line[(i + 1) % n]) * 0.25 }
        }
        let step = length / Double(n)
        return line.indices.map { i in
            let u = line[i] - line[(i + n - 2) % n], v = line[(i + 2) % n] - line[i]
            let turn = atan2(u.x * v.y - u.y * v.x, u.x * v.x + u.y * v.y)
            return abs(turn) / (2 * step)
        }
    }
}

/// Reads evenly spaced values at a place on the lap (0...1, and round again)
enum Lap {
    static func wrapped(_ position: Double) -> Double {
        let rest = position.truncatingRemainder(dividingBy: 1)
        return rest < 0 ? rest + 1 : rest
    }

    static func point(at position: Double, on line: [Vector]) -> Vector {
        let x = wrapped(position) * Double(line.count)
        let i = min(Int(x), line.count - 1)
        return line[i] + (line[(i + 1) % line.count] - line[i]) * (x - Double(i))
    }

    static func value(at position: Double, in values: [Double]) -> Double {
        let x = wrapped(position) * Double(values.count)
        let i = min(Int(x), values.count - 1)
        return values[i] + (values[(i + 1) % values.count] - values[i]) * (x - Double(i))
    }

    /// The shortest way round from one place to another (-0.5...0.5)
    static func distance(from a: Double, to b: Double) -> Double {
        let d = wrapped(b - a)
        return d > 0.5 ? d - 1 : d
    }

    /// The place on the line closest to `point`. Near `current` the place itself counts as well as the distance,
    /// so a car that is being dragged doesn't jump across to a part of the track that happens to pass close by.
    static func nearest(to point: Vector, on line: [Vector], around current: Double? = nil, reach: Double = 0.12)
        -> (position: Double, distance: Double) {
        let n = line.count
        var best = (position: 0.0, distance: Double.infinity)
        var bestCost = Double.infinity
        for i in 0..<n {
            let a = line[i], ab = line[(i + 1) % n] - a
            let square = ab.x * ab.x + ab.y * ab.y
            let part = square > 0 ? min(max(((point - a).x * ab.x + (point - a).y * ab.y) / square, 0), 1) : 0
            let position = (Double(i) + part) / Double(n)
            let distance = (a + ab * part - point).length
            var cost = distance
            if let current {
                let away = abs(Lap.distance(from: current, to: position))
                guard away <= reach else { continue }
                cost += away * 60
            }
            if cost < bestCost {
                bestCost = cost
                best = (position, distance)
            }
        }
        return best
    }
}

/// Bends one circuit into another like a piece of wire: every little piece turns from its old direction to its new
/// one. What is in between always looks like a circuit; moving the points along straight lines would crumple it.
struct TrackBend {
    private let from: [Double]     // direction of every piece, in radians
    private let to: [Double]
    private let lengths: (Double, Double)
    private let centres: (Vector, Vector)

    init(from a: [Vector], to b: [Vector]) {
        let n = a.count
        precondition(b.count == n && n > 8)
        let headings = Self.unwrapped(Self.headings(a))
        let step = max(n / 64, 1)

        // The way round and the starting point of the second circuit that need the least turning
        var best: (cost: Double, start: Int, shift: Double, headings: [Double], turn: Double)?
        for direction in [1, -1] {
            let line = (0..<n).map { b[((direction * $0) % n + n) % n] }
            let raw = Self.headings(line)
            let unwrapped = Self.unwrapped(raw)
            let last = Self.remainder(raw[0] - raw[n - 1])
            let turn = 2 * .pi * ((unwrapped[n - 1] - unwrapped[0] + last) / (2 * .pi)).rounded()
            for start in stride(from: 0, to: n, by: step) {
                func heading(_ i: Int) -> Double {
                    i + start < n ? unwrapped[i + start] : unwrapped[i + start - n] + turn
                }
                var mean = 0.0
                for i in stride(from: 0, to: n, by: step) { mean += heading(i) - headings[i] }
                let shift = 2 * .pi * (mean / Double(n / step) / (2 * .pi)).rounded()
                var cost = 0.0
                for i in stride(from: 0, to: n, by: step) {
                    let difference = heading(i) - headings[i] - shift
                    cost += difference * difference
                }
                if cost < best?.cost ?? .infinity { best = (cost, start, shift, unwrapped, turn) }
            }
        }
        let match = best!
        from = headings
        to = (0..<n).map { i in
            let j = i + match.start
            return (j < n ? match.headings[j] : match.headings[j - n] + match.turn) - match.shift
        }
        lengths = (ClosedLine.length(a), ClosedLine.length(b))
        centres = (Self.centre(a), Self.centre(b))
    }

    /// - Parameters:
    ///   - part: 0 is the first circuit, 1 the second
    ///   - box: what is in between never gets larger than this
    func line(at part: Double, within box: CGRect) -> [Vector] {
        let n = from.count
        let step = (lengths.0 + (lengths.1 - lengths.0) * part) / Double(n)
        var line: [Vector] = []
        line.reserveCapacity(n)
        var place = Vector.zero
        for i in 0..<n {
            line.append(place)
            let heading = from[i] + (to[i] - from[i]) * part
            place += Vector(cos(heading), sin(heading)) * step
        }
        // Where the end misses the start, every piece takes its share of the gap
        let gap = place
        for i in 0..<n { line[i] -= gap * (Double(i) / Double(n)) }

        let centre = Self.centre(line)
        let wanted = centres.0 + (centres.1 - centres.0) * part
        let bounds = ClosedLine.bounds(line)
        let scale = Double(min(1, box.width / max(bounds.width, 1), box.height / max(bounds.height, 1)))
        var moved = line.map { wanted + ($0 - centre) * scale }
        // Keep it inside of the box
        let now = ClosedLine.bounds(moved)
        let push = Vector(Double(max(box.minX - now.minX, 0) - max(now.maxX - box.maxX, 0)),
                          Double(max(box.minY - now.minY, 0) - max(now.maxY - box.maxY, 0)))
        if push != .zero { moved = moved.map { $0 + push } }
        return moved
    }

    private static func headings(_ line: [Vector]) -> [Double] {
        line.indices.map { i in
            let piece = line[(i + 1) % line.count] - line[i]
            return atan2(piece.y, piece.x)
        }
    }

    private static func remainder(_ angle: Double) -> Double {
        angle - 2 * .pi * (angle / (2 * .pi)).rounded()
    }

    private static func unwrapped(_ headings: [Double]) -> [Double] {
        var result = [headings[0]]
        result.reserveCapacity(headings.count)
        for i in 1..<headings.count { result.append(result[i - 1] + remainder(headings[i] - headings[i - 1])) }
        return result
    }

    private static func centre(_ line: [Vector]) -> Vector {
        line.reduce(Vector.zero, +) / Double(line.count)
    }
}
