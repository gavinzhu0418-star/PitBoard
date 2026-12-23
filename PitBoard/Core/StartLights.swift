import Foundation

/// The start procedure as a reaction test: five red lights come on one second apart, stay on for a while that nobody
/// can predict, and go out. Times are seconds of the system clock, the one mouse and key events carry.
struct StartLights: Equatable {
    enum Phase: Equatable {
        case off
        /// This many lights are on, more to come
        case lighting(Int)
        /// All five are on
        case holding
        /// They went out at this moment
        case out(TimeInterval)
        case reacted(after: TimeInterval)
        case jumpStart
    }

    private(set) var phase: Phase = .off
    private var nextChange: TimeInterval = .infinity
    private var hold: TimeInterval = 1

    /// Between two lights
    static let interval: TimeInterval = 1
    /// From the press until the first light
    static let lead: TimeInterval = 0.7
    /// How long all five stay on: like in a race, never the same
    static let holdRange: ClosedRange<TimeInterval> = 0.4...3
    /// Somebody who hasn't reacted by now has gone to get a coffee
    static let patience: TimeInterval = 5
    /// How long a result stays
    static let resultTime: TimeInterval = 5

    var isRunning: Bool {
        switch phase {
        case .lighting, .holding, .out: true
        case .off, .reacted, .jumpStart: false
        }
    }

    var lightsOn: Int {
        switch phase {
        case .lighting(let count): count
        case .holding: 5
        case .off, .out, .reacted, .jumpStart: 0
        }
    }

    mutating func start(at now: TimeInterval, hold: TimeInterval) {
        phase = .lighting(0)
        nextChange = now + Self.lead
        self.hold = hold
    }

    /// Call once per frame. `shown` is the moment the frame reaches the screen. Returns whether something changed.
    mutating func advance(to shown: TimeInterval) -> Bool {
        guard shown >= nextChange else { return false }
        switch phase {
        case .lighting(let count):
            if count < 4 {
                phase = .lighting(count + 1)
                nextChange = shown + Self.interval
            } else {
                phase = .holding
                nextChange = shown + hold
            }
        case .holding:
            phase = .out(shown)
            nextChange = shown + Self.patience
        case .out, .reacted, .jumpStart:
            stop()
        case .off:
            return false
        }
        return true
    }

    /// The moment of the click or the key press
    mutating func press(at time: TimeInterval) {
        switch phase {
        case .out(let since):
            // Nobody reacts within a tenth of a second (sprinters are held to the same limit); that was a guess.
            phase = time - since < 0.1 ? .jumpStart : .reacted(after: time - since)
        case .lighting, .holding:
            phase = .jumpStart
        case .off, .reacted, .jumpStart:
            return
        }
        nextChange = time + Self.resultTime
    }

    mutating func stop() {
        phase = .off
        nextChange = .infinity
    }
}
