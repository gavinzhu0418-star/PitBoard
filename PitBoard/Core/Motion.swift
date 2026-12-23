import AppKit

enum Motion {
    /// With Reduce Motion on, things fade in place instead of moving.
    static var isReduced: Bool {
        return NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }
}

/// A spring described the way Apple's designers describe one: `response` is how quickly it gets there (seconds),
/// `damping` is 1 for no overshoot and lower for more bounce.
struct Spring: Equatable {
    let response: Double
    let damping: Double

    init(response: Double, damping: Double = 1) {
        self.response = max(0.01, response)
        self.damping = min(1, max(0.05, damping))
    }
}

/// Every spring in PitBoard. Nothing bounces by itself; only things that were pressed, dragged or thrown do.
extension Spring {
    // The season: one circuit bending into the next
    static let page = Spring(response: 0.42)
    /// After a flick: the swipe carried momentum, so the landing may show a trace of it.
    static let pageFlick = Spring(response: 0.42, damping: 0.86)

    // The car
    /// Following the pointer around the track. Stiff enough to feel attached, soft enough to round off hairpins.
    static let grab = Spring(response: 0.09)
    /// Rolling up to the grid for a practice start.
    static let toGrid = Spring(response: 1.5)
    static let hover = Spring(response: 0.26)
    /// Time slowing down around the pointer, and picking up again.
    static let pace = Spring(response: 0.55)
    /// The flaps of the wings. Real ones are open in half the time, but then nobody would see them move.
    static let wing = Spring(response: 0.48)
    /// The car that was chosen drives in from behind, the one before it leaves ahead.
    static let arrive = Spring(response: 0.75)
    static let leave = Spring(response: 1.0)

    // Start lights
    static let gantry = Spring(response: 0.40, damping: 0.82)
    static let press = Spring(response: 0.14)
    static let release = Spring(response: 0.30, damping: 0.62)

    // Cards
    static let grow = Spring(response: 0.42, damping: 0.88)
    static let shrink = Spring(response: 0.34)
}

/// One animated number. It always continues from where it is *now*, at the speed it has *now*,
/// so changing its target mid-flight never jumps or stalls.
struct SpringValue: Equatable {
    private(set) var value: Double
    private(set) var velocity: Double = 0
    private(set) var target: Double
    private(set) var spring: Spring

    init(_ value: Double, spring: Spring) {
        self.value = value
        self.target = value
        self.spring = spring
    }

    var isSettled: Bool { value == target && velocity == 0 }

    mutating func retarget(_ target: Double, spring: Spring? = nil) {
        self.target = target
        if let spring { self.spring = spring }
    }

    /// Hands over the speed of a finger that just let go (units per second).
    mutating func setVelocity(_ velocity: Double) {
        self.velocity = velocity
    }

    /// Puts the value somewhere directly: while a finger holds it, or on first layout.
    mutating func place(at value: Double) {
        self.value = value
        self.target = value
        self.velocity = 0
    }

    mutating func finish() { place(at: target) }

    /// Exact solution of the spring for any frame length, so a late frame can never make it unstable.
    /// Once closer to the target than `tolerance` it lands on it exactly.
    mutating func advance(by seconds: Double, tolerance: Double = 0.0005) {
        guard !isSettled, seconds > 0 else { return }

        let omega = 2 * Double.pi / spring.response
        let zeta = spring.damping
        let start = value - target
        let decay = exp(-zeta * omega * seconds)
        let distance: Double
        let speed: Double

        if zeta < 0.999 {
            let omegaD = omega * (1 - zeta * zeta).squareRoot()
            let b = (velocity + zeta * omega * start) / omegaD
            let c = cos(omegaD * seconds)
            let s = sin(omegaD * seconds)
            distance = decay * (start * c + b * s)
            speed = decay * ((b * omegaD - zeta * omega * start) * c - (start * omegaD + zeta * omega * b) * s)
        } else {
            let b = velocity + omega * start
            distance = decay * (start + b * seconds)
            speed = decay * (b - omega * (start + b * seconds))
        }

        if abs(distance) < tolerance && abs(speed) < tolerance * 20 {
            value = target
            velocity = 0
        } else {
            value = target + distance
            velocity = speed
        }
    }
}

enum GesturePhysics {
    /// How far something moving at `velocity` (units per second) would still coast:
    /// the exponential decay scrolling uses. A small flick therefore travels a long way.
    static func projectedTravel(velocity: Double, decelerationRate: Double = 0.998) -> Double {
        (velocity / 1000) * decelerationRate / (1 - decelerationRate)
    }

    /// Resistance past an edge: the further you pull, the less it follows.
    static func rubberBand(_ overshoot: Double, dimension: Double = 1, constant: Double = 0.55) -> Double {
        (overshoot * dimension * constant) / (dimension + constant * abs(overshoot))
    }

    /// The pull that produces a given rubber-banded offset, so something caught while springing back doesn't jump.
    static func pull(forRubberBanded offset: Double, dimension: Double = 1, constant: Double = 0.55) -> Double {
        let remaining = max(0.001, dimension - abs(offset))
        return (offset * dimension) / (constant * remaining)
    }

    /// `raw` inside the range, and giving way less and less beyond it.
    static func resisted(_ raw: Double, in range: ClosedRange<Double>) -> Double {
        if raw < range.lowerBound { return range.lowerBound + rubberBand(raw - range.lowerBound) }
        if raw > range.upperBound { return range.upperBound + rubberBand(raw - range.upperBound) }
        return raw
    }

    static func unresisted(_ shown: Double, in range: ClosedRange<Double>) -> Double {
        if shown < range.lowerBound { return range.lowerBound + pull(forRubberBanded: shown - range.lowerBound) }
        if shown > range.upperBound { return range.upperBound + pull(forRubberBanded: shown - range.upperBound) }
        return shown
    }
}

/// The last moments of a drag, for the speed at which it lets go.
struct VelocityTracker {
    private var samples: [(time: TimeInterval, value: Double)] = []
    /// Only the last moments before letting go count towards the speed.
    private static let window: TimeInterval = 0.09

    mutating func reset() { samples.removeAll() }

    mutating func add(_ value: Double, at time: TimeInterval) {
        samples.append((time, value))
        samples.removeAll { $0.time < time - Self.window * 2 }
    }

    /// Average speed over the last moments. A pointer that stopped before letting go gives 0, so nothing flies off.
    func velocity(at now: TimeInterval) -> Double {
        let recent = samples.filter { $0.time >= now - Self.window }
        guard let first = recent.first, let last = recent.last, last.time - first.time > 0.004 else { return 0 }
        return (last.value - first.value) / (last.time - first.time)
    }
}
