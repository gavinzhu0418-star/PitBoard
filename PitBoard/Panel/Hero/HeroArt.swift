import AppKit

/// Everything that is drawn once and then only moved around. Points, y pointing down like in the panel
enum HeroArt {
    static func draw(_ size: CGSize, scale: CGFloat, _ drawing: (CGContext) -> Void) -> CGImage? {
        Art.canvas(Int((size.width * scale).rounded(.up)), Int((size.height * scale).rounded(.up))) { context in
            context.translateBy(x: 0, y: size.height * scale)
            context.scaleBy(x: scale, y: -scale)
            context.setLineJoin(.round)
            drawing(context)
        }
    }

    /// From the middle outwards
    static func shade(_ context: CGContext, _ stops: [(CGFloat, CGColor)], from light: CGPoint? = nil, centre: CGPoint, radius: CGFloat) {
        guard let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: stops.map(\.1) as CFArray,
                                        locations: stops.map(\.0)) else { return }
        context.drawRadialGradient(gradient, startCenter: light ?? centre, startRadius: 0, endCenter: centre, endRadius: radius, options: [])
    }

    /// A round light that fades out towards its edge
    static func glow(_ paint: Paint, strength: CGFloat, size: CGSize, scale: CGFloat) -> CGImage? {
        draw(size, scale: scale) { context in
            context.scaleBy(x: 1, y: size.height / size.width)
            shade(context, [(0, strength), (0.3, strength * 0.42), (0.62, strength * 0.12), (1, 0)].map { ($0.0, paint.cgColor.copy(alpha: $0.1)!) },
                  centre: CGPoint(x: size.width / 2, y: size.width / 2), radius: size.width / 2)
        }
    }

    /// A piece of text. It costs nothing to show it again.
    static func text(_ string: String, font: NSFont, color: NSColor, scale: CGFloat) -> CGImage? {
        let text = NSAttributedString(string: string, attributes: [.font: font, .foregroundColor: color])
        let size = text.size()
        return draw(CGSize(width: size.width.rounded(.up) + 2, height: size.height.rounded(.up)), scale: scale) { context in
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: true)
            text.draw(at: CGPoint(x: 1, y: 0))
            NSGraphicsContext.restoreGraphicsState()
        }
    }

    /// Always the same, for places that should look random
    static func random(_ i: Int, _ k: Int) -> Double {
        let x = sin(Double(i) * 127.1 + Double(k) * 311.7) * 43758.5453
        return x - x.rounded(.down)
    }

    /// A handful of stars
    static func stars(scale: CGFloat) -> CGImage? {
        draw(CGSize(width: HeroLayout.size.width, height: HeroLayout.horizon), scale: scale) { context in
            for i in 0..<90 {
                let size = (0.35 + random(i, 3) * 0.75) * 1.4
                let height = 0.84 * Double(HeroLayout.horizon)
                context.setFillColor(CGColor(gray: 1, alpha: 0.15 + random(i, 4) * 0.55))
                context.fillEllipse(in: CGRect(x: random(i, 1) * Double(HeroLayout.size.width), y: random(i, 2) * height, width: size, height: size))
            }
        }
    }

    /// Wind-blown grain of asphalt, light and dark, to be laid over the road
    static func grain(scale: CGFloat) -> CGImage? {
        let side = 96
        return Art.canvas(side, side) { context in
            for y in 0..<side {
                for x in 0..<side {
                    let value = random(y * side + x, 5) + random(y * side + x, 6) - 1
                    context.setFillColor(CGColor(gray: value > 0 ? 1 : 0, alpha: abs(value) * (value > 0 ? 0.10 : 0.26)))
                    context.fill(CGRect(x: x, y: y, width: 1, height: 1))
                }
            }
        }
    }
}

// MARK: - The circuit

extension HeroArt {
    /// The part of the picture that a circuit and its kerbs can reach
    static let surfaceFrame = HeroLayout.track.insetBy(dx: -10, dy: -10)

    /// What lies on the asphalt: grain, rubber, kerbs in the corners, the racing line, the start line and the grid.
    /// The line glows red where the cars are slow, and turns white where they are fast.
    static func surface(_ line: [Vector], speed: [Double], scale: CGFloat) -> CGImage? {
        let turning = turning(line)
        return draw(surfaceFrame.size, scale: scale) { context in
            context.translateBy(x: -surfaceFrame.minX, y: -surfaceFrame.minY)
            let path = Track.path(line)
            context.saveGState()
            context.addPath(path)
            context.setLineWidth(HeroLayout.road)
            context.replacePathWithStrokedPath()
            context.clip()
            if let grain = grain(scale: scale) {
                context.draw(grain, in: CGRect(x: surfaceFrame.minX, y: surfaceFrame.minY, width: CGFloat(grain.width) / scale, height: CGFloat(grain.height) / scale), byTiling: true)
            }
            for (width, alpha) in [(7.4, 0.10), (5.6, 0.13), (3.8, 0.16)] {
                context.addPath(path)
                context.setLineWidth(width)
                context.setStrokeColor(CGColor(gray: 0, alpha: alpha))
                context.strokePath()
            }
            context.restoreGState()
            kerbs(context, line, turning)
            racingLine(context, line, speed)
            grid(context, line)
        }
    }

    /// How far the line turns at every point, in radians; positive to the right
    private static func turning(_ line: [Vector]) -> [Double] {
        let n = line.count
        var smooth = line
        for _ in 0..<4 { smooth = smooth.indices.map { (smooth[($0 + n - 1) % n] + smooth[$0] * 2 + smooth[($0 + 1) % n]) * 0.25 } }
        return smooth.indices.map { i in
            let u = smooth[i] - smooth[(i + n - 2) % n], v = smooth[(i + 2) % n] - smooth[i]
            return atan2(u.x * v.y - u.y * v.x, u.x * v.x + u.y * v.y)
        }
    }

    /// The line moved to its right by `distance` (or to its left)
    static func offset(_ line: [Vector], by distance: Double) -> [Vector] {
        let n = line.count
        return line.indices.map { i in
            let along = line[(i + 1) % n] - line[(i + n - 1) % n]
            return line[i] + Vector(-along.y, along.x) / max(along.length, 0.001) * distance
        }
    }

    /// Red and white, on the inside of every corner and where the cars run wide after it
    private static func kerbs(_ context: CGContext, _ line: [Vector], _ turning: [Double]) {
        let n = line.count, block = 3
        let sharp = turning.map(abs)
        context.setLineWidth(2.3)
        context.setLineCap(.butt)
        for side in [1.0, -1.0] {
            let edge = offset(line, by: side * 6)
            for start in stride(from: 0, to: n, by: block) {
                let isInside = turning[start] * side > 0
                let before = (1...6).map { sharp[(start + n - $0) % n] }.max() ?? 0
                guard isInside ? sharp[start] > 0.075 : sharp[start] < 0.12 && before > 0.12 else { continue }
                context.setStrokeColor((start / block).isMultiple(of: 2) ? CGColor(srgbRed: 0.95, green: 0.95, blue: 0.95, alpha: 1)
                    : CGColor(srgbRed: 0.85, green: 0.11, blue: 0.09, alpha: 1))
                for i in start..<(start + block) {
                    // Inside of a hairpin the edge would run backwards.
                    let from = edge[i % n], to = edge[(i + 1) % n], along = line[(i + 1) % n] - line[i % n]
                    guard (to - from).x * along.x + (to - from).y * along.y > 0.15 * along.x * along.x + 0.15 * along.y * along.y else { continue }
                    context.move(to: CGPoint(from))
                    context.addLine(to: CGPoint(to))
                }
                context.strokePath()
            }
        }
    }

    private static func racingLine(_ context: CGContext, _ line: [Vector], _ speed: [Double]) {
        let stops: [(Double, SIMD3<Double>)] = [(0, SIMD3(0.98, 0.20, 0.12)), (0.35, SIMD3(1, 0.56, 0.16)), (0.7, SIMD3(1, 0.86, 0.55)), (1, SIMD3(0.96, 0.97, 1))]
        let n = line.count
        context.saveGState()
        context.setAlpha(0.82)
        context.beginTransparencyLayer(auxiliaryInfo: nil)
        context.setLineWidth(1.5)
        context.setLineCap(.butt)
        for i in stride(from: 0, to: n, by: 2) {
            let part = min(max((speed[i] * 3.6 - 85) / 215, 0), 1)
            let after = stops.dropFirst().first { $0.0 >= part } ?? stops[3], before = stops.last { $0.0 <= part } ?? stops[0]
            let share = after.0 > before.0 ? (part - before.0) / (after.0 - before.0) : 0
            let colour = before.1 + (after.1 - before.1) * share
            context.setStrokeColor(CGColor(srgbRed: colour.x, green: colour.y, blue: colour.z, alpha: 1))
            // One piece further than the next one begins, or there would be gaps between them.
            context.move(to: CGPoint(line[i]))
            for next in 1...3 { context.addLine(to: CGPoint(line[(i + next) % n])) }
            context.strokePath()
        }
        context.endTransparencyLayer()
        context.restoreGState()
    }

    /// The chequered line, and the first eight places behind it
    private static func grid(_ context: CGContext, _ line: [Vector]) {
        func at(_ position: Double, _ drawing: () -> Void) {
            let point = Lap.point(at: position, on: line)
            context.saveGState()
            context.translateBy(x: point.x, y: point.y)
            context.rotate(by: Track.heading(at: position, on: line))
            drawing()
            context.restoreGState()
        }
        let lap = ClosedLine.length(line), tile = Double(HeroLayout.road) / 6
        at(0) {
            for column in 0..<2 {
                for row in 0..<6 {
                    context.setFillColor(CGColor(gray: (column + row).isMultiple(of: 2) ? 0.96 : 0.07, alpha: 1))
                    context.fill(CGRect(x: tile * Double(column - 1), y: tile * Double(row - 3), width: tile, height: tile))
                }
            }
        }
        context.setStrokeColor(CGColor(gray: 1, alpha: 0.78))
        context.setLineWidth(0.6)
        for place in 0..<8 {
            at(-(7 + Double(place) * 4.2) / lap) {
                let lane = place.isMultiple(of: 2) ? -2.8 : 2.8
                context.move(to: CGPoint(x: -1.7, y: lane - 1.7))
                context.addLine(to: CGPoint(x: 0, y: lane - 1.7))
                context.addLine(to: CGPoint(x: 0, y: lane + 1.7))
                context.addLine(to: CGPoint(x: -1.7, y: lane + 1.7))
                context.strokePath()
            }
        }
    }

    /// A bracket beside a stretch of the circuit, on the side where there is more room
    static func bracket(_ zone: ClosedRange<Double>, beside line: [Vector]) -> CGPath {
        let n = line.count, distance = 10.4
        let first = Int((zone.lowerBound * Double(n)).rounded()), last = max(Int((zone.upperBound * Double(n)).rounded()), first + 1)
        let picture = CGRect(origin: .zero, size: HeroLayout.size).insetBy(dx: 3, dy: 3)
        let sides = [distance, -distance].map { side -> (points: [Vector], room: Double) in
            let edge = offset(line, by: side)
            let points = (first...last).map { edge[$0 % n] }
            var room = Double.infinity
            for (index, point) in points.enumerated() where index.isMultiple(of: 3) {
                if !picture.contains(CGPoint(point)) { room = 0 }
                for i in stride(from: 0, to: n, by: 3) {
                    // Its own stretch doesn't count.
                    let away = min((i - first - index + 2 * n) % n, (first + index - i + 2 * n) % n)
                    if away > 14 { room = min(room, (line[i] - point).length) }
                }
            }
            return (points, room)
        }
        let points = sides[0].room >= sides[1].room ? sides[0].points : sides[1].points
        let path = CGMutablePath()
        func hook(_ point: Vector, _ index: Int) -> CGPoint {
            let inwards = line[index % n] - point
            return CGPoint(point + inwards / max(inwards.length, 0.001) * 2.6)
        }
        path.move(to: hook(points[0], first))
        points.forEach { path.addLine(to: CGPoint($0)) }
        path.addLine(to: hook(points[points.count - 1], last))
        return path
    }
}
