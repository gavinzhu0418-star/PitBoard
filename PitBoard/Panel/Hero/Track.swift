import AppKit

/// Where things are in the upper part of the panel. Points, from the top left corner.
enum HeroLayout {
    static let size = PanelStyle.heroSize
    static let margin: CGFloat = 20
    /// The circuit fills this as far as its shape allows
    static let track = CGRect(x: 270, y: 38, width: 368, height: 170)
    /// For the lap that is being driven, whichever is free
    static let readouts = [CGRect(x: 543, y: 17, width: 97, height: 36), CGRect(x: 543, y: 172, width: 97, height: 36)]
    /// Fingers travel this far from one round to the next
    static let pageWidth: Double = 300

    /// Asphalt, and everything up to the edge of the verge
    static let road: CGFloat = 11
    static let kerb: CGFloat = 14.2

    // The road along the bottom, with the large car on it
    static let horizon: CGFloat = 223
    /// The near edge of that road. The schedule hangs below it.
    static let timeline: CGFloat = 292
    static let car = CGRect(x: 26, y: 194, width: 379, height: 97.5)
    /// Points per metre
    static let carScale: Double = 64
    static let display = CGRect(x: 404, y: 231, width: 236, height: 56)
    /// One dot for every car there is to choose
    static let picker = CGRect(x: 12, y: 231, width: 23, height: 52)

    // One tick for every round of the season
    static let ticksStart: CGFloat = 164
    static let ticksCentre: CGFloat = 24
    static let ticksPitch: CGFloat = 5

    // The five lights: small above the road, large for a practice start
    static let lights = CGRect(x: 20, y: 174, width: 98, height: 22)
    static let largeLights = CGRect(x: 20, y: 90, width: 242, height: 56)
}

/// A circuit, ready to be drawn
@MainActor
final class Track {
    let info: CircuitInfo
    let line: TrackLine
    /// The line at the size and place it has in the panel
    let shape: [Vector]
    /// Where the numbers of the lap go: a corner that the circuit leaves free
    let readout: CGRect
    private(set) lazy var estimate = LapTrace.estimated(on: line)

    private init(_ info: CircuitInfo, line: TrackLine, shape: [Vector], readout: CGRect) {
        self.info = info
        self.line = line
        self.shape = shape
        self.readout = readout
    }

    /// Most circuits leave one of the two right corners free. The others move aside a little, or get a little smaller.
    nonisolated static func arrange(_ line: TrackLine) -> (shape: [Vector], readout: CGRect) {
        let box = HeroLayout.track
        for scale in [1, 0.94, 0.88, 0.82] {
            let size = CGSize(width: box.width * scale, height: box.height * scale)
            let shape = line.fitted(in: CGRect(x: box.midX - size.width / 2, y: box.midY - size.height / 2, width: size.width, height: size.height))
            let room = Double(ClosedLine.bounds(shape).minX - box.minX)
            for move in stride(from: 0, through: max(room, 0), by: 8) {
                let moved = shape.map { $0 - Vector(move, 0) }
                for corner in HeroLayout.readouts where moved.allSatisfy({ corner.distance(to: $0) > Double(HeroLayout.kerb) / 2 + 10 }) {
                    return (moved, corner)
                }
            }
        }
        return (line.fitted(in: box), HeroLayout.readouts[0])
    }

    private static var prepared: [String: Track] = [:]

    /// nil for circuits PitBoard doesn't have an outline of
    static func named(_ circuitId: String?) -> Track? {
        guard let info = Circuits.named(circuitId) else { return nil }
        if let known = prepared[info.id] { return known }
        let line = TrackLine(outline: info.outline, rotation: info.rotation)
        let (shape, readout) = arrange(line)
        let track = Track(info, line: line, shape: shape, readout: readout)
        prepared[info.id] = track
        return track
    }

    /// Prepares every circuit in the background, so that a season can fly past without a hitch.
    static func prepareAll() {
        Task.detached(priority: .utility) {
            for info in Circuits.table {
                let line = TrackLine(outline: info.outline, rotation: info.rotation)
                let (shape, readout) = arrange(line)
                await MainActor.run {
                    if prepared[info.id] == nil { prepared[info.id] = Track(info, line: line, shape: shape, readout: readout) }
                }
            }
        }
    }

    /// The direction of the road at a place on the lap, in radians
    nonisolated static func heading(at position: Double, on line: [Vector]) -> Double {
        let ahead = Lap.point(at: position + 0.0035, on: line) - Lap.point(at: position - 0.0035, on: line)
        return atan2(ahead.y, ahead.x)
    }

    nonisolated static func path(_ line: [Vector]) -> CGPath {
        let path = CGMutablePath()
        guard let first = line.first else { return path }
        path.move(to: CGPoint(first))
        for point in line.dropFirst() { path.addLine(to: CGPoint(point)) }
        path.closeSubpath()
        return path
    }
}

extension CGPoint {
    init(_ vector: Vector) { self.init(x: vector.x, y: vector.y) }
}

extension Vector {
    init(_ point: CGPoint) { self.init(Double(point.x), Double(point.y)) }
}

private extension CGRect {
    func distance(to point: Vector) -> Double {
        let x = max(Double(minX) - point.x, 0, point.x - Double(maxX)), y = max(Double(minY) - point.y, 0, point.y - Double(maxY))
        return Vector(x, y).length
    }
}
