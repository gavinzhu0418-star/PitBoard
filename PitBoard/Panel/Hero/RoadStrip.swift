import AppKit

/// The road along the bottom of the picture: stands and floodlights behind it, kerb, asphalt, and the cars on it.
/// The cars stay where they are; everything else runs past them.
@MainActor
final class RoadStrip {
    /// Behind the circuit
    let distance = CALayer()
    let layer = CALayer()

    private let stands: Belt
    private let floodlights: Belt
    private let streaks: Belt
    private let kerb: Belt
    private let blurredKerb: Belt
    private let shade = CALayer()
    private let lane = CALayer()
    private let scale: CGFloat
    private var cars: [LargeCar] = []

    init(scale: CGFloat) {
        self.scale = scale
        let bounds = CGRect(origin: .zero, size: HeroLayout.size), top = HeroLayout.horizon
        stands = Belt("scene-skyline", y: top + 5 - 57)
        floodlights = Belt("scene-skyline-lights", y: top + 5 - 57)
        streaks = Belt("scene-streaks", y: top + 3)
        kerb = Belt("scene-kerb", y: top)
        blurredKerb = Belt("scene-kerb-fast", y: top)

        for layer in [distance, layer, lane] { layer.frame = bounds }
        distance.addSublayer(stands.layer)
        distance.addSublayer(floodlights.layer)

        let road = CALayer()
        road.contents = Art.named("scene-road")
        road.frame = CGRect(x: 0, y: top + 3, width: bounds.width, height: HeroLayout.timeline - top - 3)
        layer.addSublayer(road)
        for belt in [streaks, kerb, blurredKerb] { layer.addSublayer(belt.layer) }
        shade.backgroundColor = .black
        shade.frame = CGRect(x: 0, y: top, width: bounds.width, height: HeroLayout.timeline - top)
        layer.addSublayer(shade)
        layer.addSublayer(lane)
    }

    /// - Parameter night: 0 by day, 1 once the floodlights are on
    func light(_ night: Double) {
        floodlights.layer.opacity = Float(night)
        shade.opacity = Float(0.17 * night)
    }

    /// - Parameters:
    ///   - way: how far everything has moved so far, in points
    ///   - blur: 0 while standing, 1 when the kerb is a blur
    func roll(_ way: Double, blur: Double) {
        stands.show(way * 0.04)
        floodlights.show(way * 0.04)
        streaks.show(way * 1.7)
        kerb.show(way)
        blurredKerb.show(way)
        blurredKerb.layer.opacity = Float(blur)
        streaks.layer.opacity = Float(blur)
    }

    // MARK: - Cars

    /// Puts a car on the road, or finds the one that is there. nil when its pictures are missing
    func car(_ kind: TeamCar) -> LargeCar? {
        if let known = cars.first(where: { $0.car == kind }) { return known }
        guard let car = LargeCar(kind, scale: scale) else { return nil }
        lane.addSublayer(car.layer)
        cars.append(car)
        return car
    }

    func keepOnly(_ kinds: [TeamCar]) {
        for car in cars where !kinds.contains(car.car) { car.layer.removeFromSuperlayer() }
        cars.removeAll { !kinds.contains($0.car) }
    }
}

/// A picture as wide as the panel's upper part that joins on to itself, and can go past for ever
@MainActor
private final class Belt {
    let layer = CALayer()
    private let y: CGFloat
    private static let width = Double(HeroLayout.size.width)

    init(_ name: String, y: CGFloat) {
        self.y = y
        layer.anchorPoint = .zero
        let picture = Art.named(name)
        for i in 0..<2 {
            let part = CALayer()
            part.contents = picture
            part.frame = CGRect(x: Double(i) * Self.width, y: 0, width: Self.width, height: Double(picture?.height ?? 0) / 2)
            layer.addSublayer(part)
        }
        show(0)
    }

    /// - Parameter way: how far the cars have come
    func show(_ way: Double) {
        let rest = way.truncatingRemainder(dividingBy: Self.width)
        layer.position = CGPoint(x: rest > 0 ? -rest : -rest - Self.width, y: Double(y))
    }
}
