import AppKit

/// The five start lights. Small, they count the days of race week; large, they start a race.
@MainActor
final class Gantry {
    let layer = CALayer()

    private let housing = CALayer()
    private var lamps: [(off: CALayer, on: CALayer, glow: CALayer)] = []
    private var lit = -1
    private var shown: (size: Double, press: Double, opacity: Double)?

    private static let largeDiameter: CGFloat = 34

    init(scale: CGFloat) {
        housing.cornerCurve = .continuous
        housing.borderWidth = 0.5
        housing.borderColor = CGColor(gray: 1, alpha: 0.14)
        layer.addSublayer(housing)
        let off = Art.named("lamp-off"), on = Art.named("lamp-on")
        let glow = HeroArt.glow(Paint(0xFF2A1E), strength: 0.85, size: CGSize(width: Self.largeDiameter * 3, height: Self.largeDiameter * 3), scale: scale)
        lamps = (0..<5).map { _ in
            let lamp = (off: CALayer(), on: CALayer(), glow: CALayer())
            for (layer, picture) in [(lamp.off, off), (lamp.glow, glow), (lamp.on, on)] {
                layer.contents = picture
                layer.minificationFilter = .trilinear
                self.layer.addSublayer(layer)
            }
            lamp.on.opacity = 0
            lamp.glow.opacity = 0
            return lamp
        }
    }

    /// - Parameters:
    ///   - size: 0 is small, 1 large; the spring in between may go a little past both
    ///   - press: 1 while it is held down
    func show(size: Double, press: Double, opacity: Double) {
        if let shown, shown == (size, press, opacity) { return }
        shown = (size, press, opacity)
        let small = HeroLayout.lights, large = HeroLayout.largeLights
        func mix(_ a: CGFloat, _ b: CGFloat) -> CGFloat { a + (b - a) * size }
        let squeeze = 1 - 0.05 * press
        let frame = CGRect(x: mix(small.minX, large.minX), y: mix(small.minY, large.minY),
                           width: mix(small.width, large.width), height: mix(small.height, large.height))
        let centre = CGPoint(x: frame.midX, y: frame.midY)
        layer.opacity = Float(opacity)
        layer.position = centre
        layer.transform = CATransform3DMakeScale(squeeze, squeeze, 1)

        housing.bounds = CGRect(origin: .zero, size: frame.size)
        housing.position = .zero
        housing.cornerRadius = mix(11, 24)
        housing.backgroundColor = CGColor(srgbRed: 0.03, green: 0.032, blue: 0.04, alpha: mix(0.62, 0.8))

        let diameter = max(mix(12, Self.largeDiameter), 1), pitch = mix(18, Self.largeDiameter + 10)
        for (index, lamp) in lamps.enumerated() {
            let place = CGPoint(x: CGFloat(index - 2) * pitch, y: 0)
            for layer in [lamp.off, lamp.on] {
                layer.bounds = CGRect(x: 0, y: 0, width: diameter, height: diameter)
                layer.position = place
            }
            lamp.glow.bounds = CGRect(x: 0, y: 0, width: diameter * 3, height: diameter * 3)
            lamp.glow.position = place
        }
    }

    /// Real lights come on within a few hundredths of a second, and go out at once.
    func light(_ count: Int) {
        guard count != lit else { return }
        lit = count
        for (index, lamp) in lamps.enumerated() {
            let isOn = index < count
            for layer in [lamp.on, lamp.glow] where (layer.opacity == 1) != isOn {
                layer.opacity = isOn ? 1 : 0
                layer.removeAllAnimations()
                guard isOn else { continue }
                let rise = CABasicAnimation(keyPath: "opacity")
                rise.fromValue = 0
                rise.duration = 0.06
                layer.add(rise, forKey: "rise")
            }
        }
    }
}
