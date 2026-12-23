import Foundation

/// What the wings may do and what the hybrid may give and take. It depends on the year a lap was driven in.
enum CarRules: Equatable {
    /// Until 2025: the flap of the rear wing opens on the straights (DRS), and the electric motor has 120 kW.
    case drs
    /// Since 2026: both wings lie flat in the Straight Mode zones, and the electric motor has 350 kW.
    case straightMode

    init(year: Int) { self = year < 2026 ? .drs : .straightMode }

    /// Kilowatts the motor may add at a speed in km/h. Since 2026 it fades out towards the top speed.
    func deployment(at speed: Double) -> Double {
        switch self {
        case .drs: 120
        case .straightMode: speed < 340 ? min(350, max(1800 - 5 * speed, 0)) : max(6900 - 20 * speed, 0)
        }
    }

    /// Kilowatts that go back into the battery
    var braking: Double { self == .drs ? 120 : 350 }
    var lifting: Double { self == .drs ? 60 : 250 }
    var coasting: Double { self == .drs ? 25 : 90 }

    /// What the battery holds between empty and full, in megajoules
    static let capacity = 4.0
}

/// Wings, pedals and battery at every point of a lap. Speed and pedals are measured. Whether the wings are open was
/// only sent until 2025, and nobody publishes what the battery does, so these two are worked out from the rest.
struct CarSystems: Equatable {
    /// The wings lie flat
    let isOpen: [Bool]
    /// Kilowatts: above 0 the motor drives the car, below 0 it charges the battery
    let power: [Double]
    /// 0...1
    let charge: [Double]
    /// 0...1
    let brake: [Double]
    let throttle: [Double]
    let gear: [Int]
    /// How far up the current gear is revved, 0...1
    let revs: [Double]

    enum Flow { case deploying, recharging, resting }

    func flow(at position: Double) -> Flow {
        let power = power[index(position)]
        return power > 40 ? .deploying : power < -15 ? .recharging : .resting
    }

    func index(_ position: Double) -> Int { min(Int(Lap.wrapped(position) * Double(power.count)), power.count - 1) }

    /// The stretches of the lap on which the wings are open, as parts of it; one may run across the start line
    var zones: [ClosedRange<Double>] {
        let n = isOpen.count
        guard let start = isOpen.indices.first(where: { !isOpen[$0] }), isOpen.contains(true) else { return [] }
        var zones: [ClosedRange<Double>] = [], from: Int?
        for i in start...(start + n) {
            if isOpen[i % n] { from = from ?? i } else if let first = from {
                zones.append(Double(first) / Double(n)...Double(i) / Double(n))
                from = nil
            }
        }
        return zones
    }
}

extension CarSystems {
    /// - Parameters:
    ///   - curvature: 1 / radius in metres at every point
    ///   - zones: how many Straight Mode zones the FIA set on this circuit; nil when it isn't known
    init(trace: LapTrace, track: TrackLine, rules: CarRules, zones: Int? = nil) {
        let n = trace.speed.count
        let step = track.length / Double(n)
        let speed = trace.speed
        let seconds = (0..<n).map { i in step / max((speed[i] + speed[(i + 1) % n]) / 2, 1) }
        // Metres per second squared, over a few points because telemetry comes in whole km/h
        let reach = 3
        let acceleration = (0..<n).map { i -> Double in
            let after = speed[(i + reach) % n], before = speed[(i + n - reach) % n]
            return (after * after - before * before) / (4 * Double(reach) * step)
        }

        // Pedals: measured, or what the speed says about them
        let throttle = trace.throttle ?? (0..<n).map { i in
            acceleration[i] > 0.7 || speed[i] > 80 && acceleration[i] > -1.5 ? 1 : acceleration[i] < -4 ? 0 : 0.45
        }
        let brake = trace.brake ?? acceleration.map { $0 < -9 ? 1 : 0 }

        isOpen = Self.wings(trace: trace, throttle: throttle, seconds: seconds, curvature: track.curvature, rules: rules, zones: zones)

        // What the motor would do if there were no end to the battery
        let request = (0..<n).map { i -> Double in
            if brake[i] > 0.1 { return speed[i] > 14 ? -rules.braking : 0 }
            if throttle[i] < 0.1 { return -rules.lifting }
            if throttle[i] < 0.9 { return -rules.coasting }
            // Slower at full throttle: the engine is charging the battery while the car is on the straight.
            if rules == .straightMode, speed[i] > 66, acceleration[i] < -0.25 { return -rules.lifting }
            // Below 65 km/h the tyres couldn't use any more power, by 115 km/h they can use all of it.
            return rules.deployment(at: speed[i] * 3.6) * min(max((speed[i] - 18) / 14, 0), 1)
        }
        (power, charge) = Self.balanced(Self.calmed(request, seconds: seconds), speed: speed, seconds: seconds)
        self.brake = brake
        self.throttle = throttle
        (gear, revs) = Self.gears(trace)
    }

    /// Where the wings are open
    private static func wings(trace: LapTrace, throttle: [Double], seconds: [Double], curvature: [Double], rules: CarRules, zones: Int?) -> [Bool] {
        if rules == .drs, let flap = trace.flap { return flap }
        let n = throttle.count
        if zones == 0 { return Array(repeating: false, count: n) }
        // Flat out and hardly turning, for more than three seconds: that is what the FIA asks of a zone.
        let candidates = runs(of: (0..<n).map { throttle[$0] > 0.95 && trace.speed[$0] > 42 && curvature[$0] < 1 / 420 }, bridging: 3)
            .map { (run: $0, time: $0.reduce(0) { $0 + seconds[$1 % n] }) }
            .sorted { $0.time > $1.time }
        let few = rules == .drs ? 2 : zones ?? 4
        var open = Array(repeating: false, count: n)
        for (index, candidate) in candidates.enumerated() where index < few && (candidate.time > 3 || index == 0 && candidate.time > 2) {
            candidate.run.forEach { open[$0 % n] = true }
        }
        return open
    }

    /// Unbroken stretches of `true`. They may run across the start line, so the indices go on beyond the last one.
    private static func runs(of values: [Bool], bridging gap: Int) -> [Range<Int>] {
        let n = values.count
        guard let start = values.firstIndex(of: false) else { return values.isEmpty ? [] : [0..<n] }
        var result: [Range<Int>] = [], from: Int?
        for i in start...(start + n) {
            if values[i % n] { from = from ?? i } else if let first = from {
                if let last = result.last, first - last.upperBound <= gap { result[result.count - 1] = last.lowerBound..<i } else { result.append(first..<i) }
                from = nil
            }
        }
        return result
    }

    /// Without the flicker: whatever is over in less than 0.7 seconds is swallowed by what was before it.
    private static func calmed(_ power: [Double], seconds: [Double]) -> [Double] {
        let n = power.count
        var result = power
        func sign(_ value: Double) -> Int { value > 15 ? 1 : value < -15 ? -1 : 0 }
        guard let start = (0..<n).first(where: { sign(power[$0]) != sign(power[($0 + n - 1) % n]) }) else { return power }
        var i = start
        while i < start + n {
            var end = i, time = 0.0
            while end < start + n, sign(power[end % n]) == sign(power[i % n]) { time += seconds[end % n]; end += 1 }
            if time < 0.7 { for k in i..<end { result[k % n] = result[(i + n - 1) % n] } }
            i = end
        }
        return result
    }

    /// The battery ends a lap as full as it began. What comes in while braking goes out where it helps most: at low
    /// speed. So there is a speed above which the motor rests, and this finds it.
    private static func balanced(_ request: [Double], speed: [Double], seconds: [Double]) -> (power: [Double], charge: [Double]) {
        let n = request.count
        func power(upTo limit: Double, taking part: Double) -> [Double] {
            (0..<n).map { i in
                guard request[i] > 0 else { return request[i] * part }
                return request[i] * min(max((limit - speed[i]) / 4 + 0.5, 0), 1)
            }
        }
        func megajoules(_ power: [Double]) -> Double { zip(power, seconds).reduce(0) { $0 + $1.0 * $1.1 } / 1000 }

        var low = 0.0, high = 110.0, part = 1.0
        let given = megajoules(power(upTo: high, taking: 0)), taken = -megajoules(request.map { min($0, 0) })
        if given < taken { part = taken > 0 ? given / taken : 0 } else {
            for _ in 0..<40 {
                let middle = (low + high) / 2
                if megajoules(power(upTo: middle, taking: 1)) > 0 { high = middle } else { low = middle }
            }
        }
        let result = power(upTo: high, taking: part)

        var level = 0.0
        let levels = (0..<n).map { i -> Double in
            defer { level -= result[i] * seconds[i] / 1000 }
            return level
        }
        let lowest = levels.min() ?? 0, span = max((levels.max() ?? 0) - lowest, 0.001)
        // It swings as far as it has to, in the middle between empty and full.
        let share = min(span / CarRules.capacity, 0.9)
        return (result, levels.map { (1 - share) / 2 + ($0 - lowest) / span * share })
    }

    /// The gear that usually goes with a speed in km/h
    static func gear(at speed: Double) -> Int {
        1 + [95.0, 128, 160, 194, 229, 264, 300].filter { speed >= $0 }.count
    }

    /// Gears and revs. Without telemetry the gear follows from the speed.
    private static func gears(_ trace: LapTrace) -> (gear: [Int], revs: [Double]) {
        let gear = zip(trace.gear, trace.speed).map { $0 > 0 ? min($0, 8) : self.gear(at: $1 * 3.6) }
        var fastest = Array(repeating: 1.0, count: 9)
        for (gear, speed) in zip(gear, trace.speed) { fastest[gear] = max(fastest[gear], speed) }
        return (gear, zip(gear, trace.speed).map { min(max(($1 / fastest[$0] - 0.74) / 0.26, 0), 1) })
    }
}

extension CircuitInfo {
    /// Straight Mode zones in 2026 (planetf1.com, after the last race). nil: no race there that year
    var straightModeZones: Int? {
        ["albert_park": 5, "shanghai": 4, "suzuka": 2, "miami": 3, "villeneuve": 3, "monaco": 0, "catalunya": 4, "red_bull_ring": 4,
         "silverstone": 4, "spa": 5, "hungaroring": 4, "zandvoort": 2, "monza": 4, "madring": 2, "baku": 2, "bahrain": 4,
         "marina_bay": 5, "americas": 2, "rodriguez": 3, "interlagos": 2, "vegas": 3, "losail": 4, "yas_marina": 4][id]
    }
}
