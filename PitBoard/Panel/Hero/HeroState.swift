import Foundation
import Observation

/// Where the car is on the lap that is being replayed
struct LapPlace: Equatable {
    /// Seconds since the line
    let time: Double
    let corner: String?
}

/// What the texts and buttons on the picture need to know about it
@MainActor
@Observable
final class HeroState {
    /// The round in the picture. The cards below follow as soon as it is clear that it stays.
    var shown = 0
    /// The pointer is in the upper part: the arrows show up
    var isHovering = false
    /// The pointer is at the lights
    var isAtLights = false
    /// Set while the pointer is at the track or holds the car
    var place: LapPlace?
    /// The car on the road. PitBoard remembers it.
    var car: TeamCar {
        didSet { UserDefaults.standard.set(car.rawValue, forKey: Self.carKey) }
    }

    // The practice start
    var lights: StartLights.Phase = .off
    private(set) var best: TimeInterval?
    private(set) var isNewBest = false

    var isPlaying: Bool { lights != .off }

    private static let bestKey = "bestReaction"
    private static let carKey = "car"

    init() {
        car = UserDefaults.standard.string(forKey: Self.carKey).flatMap(TeamCar.init(rawValue:)) ?? .ferrari
        let best = UserDefaults.standard.double(forKey: Self.bestKey)
        self.best = best > 0 ? best : nil
    }

    func record(_ reaction: TimeInterval) {
        isNewBest = best.map { reaction < $0 } ?? false
        guard best == nil || isNewBest else { return }
        best = reaction
        UserDefaults.standard.set(reaction, forKey: Self.bestKey)
    }
}
