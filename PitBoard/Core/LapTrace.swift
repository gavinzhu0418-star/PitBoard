import Foundation

/// How a car gets round a circuit: its speed, its gear and the time since the start line at every point of a
/// `TrackLine`.
struct LapTrace: Codable, Equatable {
    /// Metres per second
    let speed: [Double]
    /// 0 when it isn't known
    let gear: [Int]
    /// Seconds since the line
    let time: [Double]
    let lapTime: Double
    /// Pedals (0...1) and the flap of the rear wing, when they were measured. DRS wasn't sent any more after 2025.
    var throttle: [Double]?
    var brake: [Double]?
    var flap: [Bool]?

    /// Part of the lap per second
    func pace(at position: Double) -> Double {
        let share = 1 / Double(time.count)
        let x = Lap.wrapped(position) * Double(time.count)
        let i = min(Int(x), time.count - 1)
        return share / max(end(of: i) - time[i], 0.001)
    }

    /// Seconds since the line
    func time(at position: Double) -> Double {
        let x = Lap.wrapped(position) * Double(time.count)
        let i = min(Int(x), time.count - 1)
        return time[i] + (end(of: i) - time[i]) * (x - Double(i))
    }

    /// Metres per second squared, over about a hundred metres
    func acceleration(at position: Double) -> Double {
        let reach = 5 / Double(speed.count)
        let before = Lap.wrapped(position - reach), after = Lap.wrapped(position + reach)
        let seconds = time(at: after) - time(at: before)
        return (Lap.value(at: after, in: speed) - Lap.value(at: before, in: speed)) / max(seconds < 0 ? seconds + lapTime : seconds, 0.01)
    }

    private func end(of piece: Int) -> Double {
        piece + 1 < time.count ? time[piece + 1] : lapTime + time[0]
    }
}

/// Where a corner is: 0...1 of the lap
struct Corner: Codable, Equatable {
    let number: Int
    let letter: String?
    let position: Double

    var name: String { "\(number)\(letter ?? "")" }
}

/// The pole lap of the last Grand Prix weekend on a circuit
struct PoleLap: Codable, Equatable {
    let circuitId: String
    let year: Int
    let code: String
    let name: String?
    let colour: String?
    let trace: LapTrace
    var corners: [Corner]?

    /// The corner a car is in, or closest to
    func corner(at position: Double) -> Corner? {
        corners?.min { abs(Lap.distance(from: $0.position, to: position)) < abs(Lap.distance(from: $1.position, to: position)) }
    }
}

// MARK: - A lap nobody has driven yet

extension LapTrace {
    /// From the shape of the track alone: as fast as the corner allows, with braking and acceleration in between.
    /// For circuits without telemetry, and until the telemetry has arrived.
    static func estimated(on track: TrackLine) -> LapTrace {
        let n = track.points.count
        let step = track.length / Double(n)
        let topSpeed = 89.0, grip = 33.0, braking = 38.0, acceleration = 10.0

        var speed = track.curvature.map { min(topSpeed, (grip / max($0, 1e-5)).squareRoot()) }
        for _ in 0..<2 {   // twice, so that the start line is no exception
            for i in 0..<n {
                let before = speed[(i + n - 1) % n]
                let push = acceleration * max(0.15, 1 - before / 98)   // drag takes over at the top end
                speed[i] = min(speed[i], (before * before + 2 * push * step).squareRoot())
            }
            for i in stride(from: n - 1, through: 0, by: -1) {
                let after = speed[(i + 1) % n]
                speed[i] = min(speed[i], (after * after + 2 * braking * step).squareRoot())
            }
        }
        return LapTrace(speed: speed, gear: Array(repeating: 0, count: n), step: step)
    }

    private init(speed: [Double], gear: [Int], step: Double) {
        var time: [Double] = []
        var now = 0.0
        for i in speed.indices {
            time.append(now)
            now += step / max((speed[i] + speed[(i + 1) % speed.count]) / 2, 1)
        }
        self.init(speed: speed, gear: gear, time: time, lapTime: now)
    }
}

// MARK: - A lap that was driven

extension LapTrace {
    /// Seconds since the line, metres
    struct Place { let time: Double, x: Double, y: Double }
    struct Reading {
        let time: Double
        /// Metres per second
        let speed: Double
        let gear: Int
        var throttle: Double?
        var brake: Double?
        var flap: Bool?
        let isValid: Bool
    }

    /// Fits telemetry onto a circuit.
    ///
    /// The positions say where on the lap the car was at any time, but they jitter; the speeds are smooth, but adding
    /// them up drifts, and some are missing. So the speeds shape the movement and the positions keep it in place.
    /// Returns nil when the positions don't have the shape of the circuit: then it was changed, or it is another one.
    ///
    /// - Parameter outline: the circuit in metres, x to the east and y to the north, from the start line on
    static func measured(places: [Place], readings: [Reading], lapTime: Double, outline: [Vector]) -> LapTrace? {
        let n = TrackLine.count
        let smooth = ClosedLine.smoothed(outline, step: 6)
        let length = ClosedLine.length(smooth)
        let line = ClosedLine.evenlySpaced(smooth, count: n)
        let places = places.sorted { $0.time < $1.time }
        let driven = places.filter { (0...lapTime).contains($0.time) }.map { Vector($0.x, $0.y) }
        guard lapTime > 30, driven.count > 60, let map = Registration(from: driven, to: line) else { return nil }

        // Metres since the line, for every position
        var covered: [Sample] = []
        for place in places {
            let point = map.apply(Vector(place.x, place.y))
            if let last = covered.last {
                let dt = place.time - last.time
                guard dt > 0 else { continue }
                let near = Self.metres(of: point, on: line, length: length, around: last.value + dt * 50, reach: 40 + dt * 55)
                covered.append((place.time, max(near, last.value)))
            } else {
                covered.append((place.time, Self.metres(of: point, on: line, length: length, around: 0, reach: length * 0.06)))
            }
        }

        // Ten times a second from here on
        let steps = Int((lapTime * 10).rounded())
        let dt = lapTime / Double(steps)
        let metres = (0...steps).map { Self.interpolated(covered, at: Double($0) * dt) }
        let calm = Self.blurred(metres, sigma: 6)
        let good = readings.filter(\.isValid).sorted { $0.time < $1.time }
        let speeds = good.map { (time: $0.time, value: $0.speed) }
        let speed = (0...steps).map { i -> Double in
            let time = Double(i) * dt
            if let gap = Self.gap(in: speeds, at: time), gap < 0.7 { return Self.interpolated(speeds, at: time) }
            let a = max(i - 1, 0), b = min(i + 1, steps)
            return max((calm[b] - calm[a]) / (Double(b - a) * dt), 0)
        }
        var added = [0.0]
        for i in 1...steps { added.append(added[i - 1] + (speed[i] + speed[i - 1]) / 2 * dt) }
        let drift = Self.blurred(zip(metres, added).map { $0 - $1 }, sigma: 15)
        var place = zip(added, drift).map { $0 + $1 }
        let miss = place[steps] - place[0] - length   // one lap is one lap
        guard abs(miss) < length * 0.03 else { return nil }
        for i in 0...steps { place[i] -= miss * Double(i) / Double(steps) }
        for i in 1...steps { place[i] = max(place[i], place[i - 1] + 0.01) }

        // From "where at what time" to "when at what place"
        var speedAt: [Double] = [], timeAt: [Double] = [], closest: [Reading] = []
        for i in 0..<n {
            var wanted = length * Double(i) / Double(n)
            var laps = 0.0
            while wanted < place[0] { wanted += length; laps -= 1 }
            while wanted > place[steps] { wanted -= length; laps += 1 }
            let after = min(max(place.partition(after: wanted), 1), steps)
            let part = (wanted - place[after - 1]) / max(place[after] - place[after - 1], 0.001)
            let time = (Double(after - 1) + min(max(part, 0), 1)) * dt
            timeAt.append(time + laps * lapTime)
            speedAt.append(speed[after - 1] + (speed[after] - speed[after - 1]) * min(max(part, 0), 1))
            if let reading = good.min(by: { abs($0.time - time) < abs($1.time - time) }) { closest.append(reading) }
        }
        // The clock starts at the line, even if the first position was a little before or after it
        let zero = timeAt[0]
        /// nil unless every reading has it
        func all<Value>(_ value: (Reading) -> Value?) -> [Value]? {
            let values = closest.compactMap(value)
            return values.count == n ? values : nil
        }
        return LapTrace(speed: speedAt, gear: all(\.gear) ?? Array(repeating: 0, count: n), time: timeAt.map { $0 - zero }, lapTime: lapTime,
                        throttle: all(\.throttle), brake: all(\.brake), flap: all(\.flap))
    }

    private typealias Sample = (time: Double, value: Double)

    private static func interpolated(_ samples: [Sample], at time: Double) -> Double {
        guard let first = samples.first, let last = samples.last else { return 0 }
        if time <= first.time { return first.value }
        if time >= last.time { return last.value }
        var low = 0, high = samples.count - 1
        while high - low > 1 {
            let middle = (low + high) / 2
            if samples[middle].time <= time { low = middle } else { high = middle }
        }
        let a = samples[low], b = samples[high]
        return a.value + (b.value - a.value) * (time - a.time) / max(b.time - a.time, 1e-6)
    }

    /// Seconds to the closest sample
    private static func gap(in samples: [Sample], at time: Double) -> Double? {
        samples.map { abs($0.time - time) }.min()
    }

    /// Weighted average of the surroundings. Past the ends it carries on in the same direction.
    private static func blurred(_ values: [Double], sigma: Double) -> [Double] {
        let last = values.count - 1
        let reach = Int((sigma * 3).rounded(.up))
        let weights = (0...reach).map { exp(-Double($0 * $0) / (2 * sigma * sigma)) }
        return values.indices.map { i in
            var sum = 0.0, total = 0.0
            for offset in -reach...reach {
                let j = i + offset
                let value: Double
                if j < 0 { value = 2 * values[0] - values[min(-j, last)] }
                else if j > last { value = 2 * values[last] - values[max(2 * last - j, 0)] }
                else { value = values[j] }
                sum += value * weights[abs(offset)]
                total += weights[abs(offset)]
            }
            return sum / total
        }
    }

    /// Distance along the track of the closest place within `reach` metres of `around`; may be below 0 or above a lap
    private static func metres(of point: Vector, on line: [Vector], length: Double, around: Double, reach: Double) -> Double {
        let n = line.count
        let step = length / Double(n)
        var best = (distance: Double.infinity, metres: around)
        for i in Int(((around - reach) / step).rounded(.down))...Int(((around + reach) / step).rounded(.up)) {
            let a = line[((i % n) + n) % n], ab = line[(((i + 1) % n) + n) % n] - a
            let square = ab.x * ab.x + ab.y * ab.y
            let part = square > 0 ? min(max(((point - a).x * ab.x + (point - a).y * ab.y) / square, 0), 1) : 0
            let distance = (a + ab * part - point).length
            if distance < best.distance { best = (distance, (Double(i) + part) * step) }
        }
        return best.metres
    }
}

private extension Array where Element == Double {
    /// Index of the first element that is larger, in a rising array
    func partition(after value: Double) -> Int {
        var low = 0, high = count
        while low < high {
            let middle = (low + high) / 2
            if self[middle] <= value { low = middle + 1 } else { high = middle }
        }
        return low
    }
}

/// Turns, scales and moves one closed line onto another, wherever on the lap it starts
struct Registration {
    private let c: Double, s: Double
    private let from: Vector, to: Vector
    /// Average distance between the two lines, in metres
    let error: Double

    /// nil when the two don't have the same shape
    init?(from a: [Vector], to b: [Vector]) {
        let n = 240
        let a = ClosedLine.evenlySpaced(a, count: n), b = ClosedLine.evenlySpaced(b, count: n)
        let ca = a.reduce(Vector.zero, +) / Double(n), cb = b.reduce(Vector.zero, +) / Double(n)
        let da = a.map { $0 - ca }, db = b.map { $0 - cb }
        let ea = da.reduce(0.0) { $0 + $1.x * $1.x + $1.y * $1.y }
        let eb = db.reduce(0.0) { $0 + $1.x * $1.x + $1.y * $1.y }
        guard ea > 0, eb > 0 else { return nil }

        var best = (error: Double.infinity, re: 0.0, im: 0.0)
        for start in 0..<n {
            var re = 0.0, im = 0.0
            for i in 0..<n {
                let p = da[i], q = db[(i + start) % n]
                re += p.x * q.x + p.y * q.y
                im += p.x * q.y - p.y * q.x
            }
            let error = eb - (re * re + im * im) / ea
            if error < best.error { best = (error, re, im) }
        }
        c = best.re / ea
        s = best.im / ea
        from = ca
        to = cb
        error = (max(best.error, 0) / Double(n)).squareRoot()
        let scale = (c * c + s * s).squareRoot()
        guard error < 25, abs(scale - 1) < 0.05, abs(atan2(s, c)) < 0.15 else { return nil }
    }

    func apply(_ point: Vector) -> Vector {
        let p = point - from
        return to + Vector(p.x * c - p.y * s, p.x * s + p.y * c)
    }
}
