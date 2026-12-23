import AppKit

/// Two fingers moving sideways on the trackpad, or one on a Magic Mouse. Follows them from the first few points on and
/// knows how fast they were when they let go. The coasting events macOS sends afterwards are ignored: the circuits do
/// their own coasting. A plain mouse wheel (tilted, or turned with Shift held) moves one round at a time.
struct SwipeRecognizer {
    enum Event: Equatable {
        case began
        /// Points the content should have moved since `began`; positive is to the right
        case moved(Double)
        /// Points per second
        case ended(velocity: Double)
        /// One notch of a wheel; positive is forwards
        case stepped(Int)
    }

    /// The parts of a scroll event that matter here
    struct Sample {
        enum Phase { case none, began, changed, ended }

        var phase: Phase
        var isMomentum = false
        var isPrecise = true
        var x: Double
        var y: Double
        var time: TimeInterval
    }

    private enum State { case idle, undecided, following, ignoring }

    /// This much movement makes the direction clear
    private static let hysteresis = 5.0
    private static let wheelPause: TimeInterval = 0.28

    private var state: State = .idle
    private var travel = SIMD2<Double>.zero
    private var tracker = VelocityTracker()
    private var wheelTravel = 0.0
    private var lastWheel: TimeInterval = 0
    private var lastStep: TimeInterval = -.infinity

    mutating func handle(_ sample: Sample) -> Event? {
        if sample.isMomentum { return nil }
        switch sample.phase {
        case .none:
            return turnWheel(sample)
        case .began:
            state = .undecided
            travel = .zero
            tracker.reset()
            return follow(sample)
        case .changed:
            return follow(sample)
        case .ended:
            defer { state = .idle }
            return state == .following ? .ended(velocity: tracker.velocity(at: sample.time)) : nil
        }
    }

    private mutating func follow(_ sample: Sample) -> Event? {
        guard state == .undecided || state == .following else { return nil }
        travel += SIMD2(sample.x, sample.y)
        tracker.add(travel.x, at: sample.time)
        if state == .following { return .moved(travel.x) }

        guard max(abs(travel.x), abs(travel.y)) >= Self.hysteresis else { return nil }
        guard abs(travel.x) > abs(travel.y) * 1.2 else {
            state = .ignoring
            return nil
        }
        state = .following
        return .began
    }

    private mutating func turnWheel(_ sample: Sample) -> Event? {
        guard abs(sample.x) > abs(sample.y) else { return nil }
        if sample.time - lastWheel > 0.4 { wheelTravel = 0 }
        lastWheel = sample.time
        wheelTravel += sample.x
        guard abs(wheelTravel) >= (sample.isPrecise ? 30 : 0.9), sample.time - lastStep > Self.wheelPause else { return nil }
        lastStep = sample.time
        defer { wheelTravel = 0 }
        return .stepped(wheelTravel < 0 ? 1 : -1)
    }
}

extension SwipeRecognizer.Sample {
    init(_ event: NSEvent) {
        let phase: Phase
        if event.phase.contains(.began) {
            phase = .began
        } else if event.phase.contains(.changed) || event.phase.contains(.stationary) {
            phase = .changed
        } else if event.phase.contains(.ended) || event.phase.contains(.cancelled) {
            phase = .ended
        } else if event.phase.contains(.mayBegin) {
            phase = .changed   // fingers are resting on the trackpad; nothing to follow yet
        } else {
            phase = .none
        }
        self.init(phase: phase, isMomentum: !event.momentumPhase.isEmpty, isPrecise: event.hasPreciseScrollingDeltas,
                  x: Double(event.scrollingDeltaX), y: Double(event.scrollingDeltaY), time: event.timestamp)
    }
}
