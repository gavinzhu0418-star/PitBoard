import AppKit

/// Changes layers without the animations Core Animation would add by itself.
@MainActor
func withoutImplicitAnimations(_ changes: () -> Void) {
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    changes()
    CATransaction.commit()
}

/// The picture in the upper part: sky, circuit, road, cars, the ticks of the season. Knows how to show a moment, but
/// nothing about how one follows another; that is `HeroView`'s business.
@MainActor
final class HeroScene {
    /// y points down in here
    let root = CALayer()
    let gantry: Gantry
    let road: RoadStrip
    let display: WheelDisplay

    private let sky = CAGradientLayer()
    private let stars = CALayer()
    private let ground = CAGradientLayer()
    private let timeline = CALayer()
    private let progress = CALayer()

    private let circuit = CALayer()
    /// From the bottom up: the side of the slab, its verge, the white lines, the asphalt
    private let slab: [CAShapeLayer]

    private let details = CALayer()
    private let surface = CALayer()
    private let brackets = CALayer()
    private var zones: [Zone] = []
    private let tail = (0..<12).map { _ in CAShapeLayer() }
    private let carShadow = CALayer()
    private let carGlow = CALayer()
    private let car = CALayer()

    private let ticks = CALayer()
    private var tickLayers: [CALayer] = []

    private let scale: CGFloat
    private var shownLine: [Vector] = []
    private var shownLap: Lapped?
    private var surfaces: [Lapped: CGImage] = [:]
    private var shownCar: TeamCar?
    private var shownTail: Paint?

    /// A stretch where the wings may open, marked beside the road
    private struct Zone {
        let range: ClosedRange<Double>
        let layer: CAShapeLayer
        var isLit = false
    }

    /// What the drawing on the asphalt depends on
    struct Lapped: Hashable {
        let circuit: String
        let year: Int
        /// Worked out from the shape of the circuit, or driven; the first version of PitBoard didn't keep the pedals.
        let source: Source
        enum Source { case estimate, speeds, pedals }
    }

    /// The car on the circuit, in points
    private static let carLength: CGFloat = 34

    init(scale: CGFloat) {
        self.scale = scale
        gantry = Gantry(scale: scale)
        road = RoadStrip(scale: scale)
        display = WheelDisplay(scale: scale)
        let bounds = CGRect(origin: .zero, size: HeroLayout.size)
        let styles: [(drop: CGFloat, width: CGFloat, gray: CGFloat)] = [
            (3, HeroLayout.kerb, 0.075), (1.5, HeroLayout.kerb, 0.13), (0, HeroLayout.kerb, 0.31), (0, HeroLayout.road + 1.5, 0.93), (0, HeroLayout.road, 0.175),
        ]
        slab = styles.map { style in
            let layer = CAShapeLayer()
            layer.frame = bounds.offsetBy(dx: 0, dy: style.drop)
            layer.fillColor = nil
            layer.lineJoin = .round
            layer.lineWidth = style.width
            layer.strokeColor = CGColor(srgbRed: style.gray, green: style.gray * 1.02, blue: min(style.gray * 1.1, 1), alpha: 1)
            return layer
        }
        root.frame = bounds

        sky.frame = CGRect(x: 0, y: 0, width: bounds.width, height: HeroLayout.horizon + 12)
        sky.locations = [0, 0.55, 1]
        root.addSublayer(sky)
        stars.frame = CGRect(x: 0, y: 0, width: bounds.width, height: HeroLayout.horizon)
        stars.contents = HeroArt.stars(scale: scale)
        root.addSublayer(stars)
        root.addSublayer(road.distance)

        slab[0].shadowColor = .black
        slab[0].shadowOpacity = 0.5
        slab[0].shadowRadius = 5
        slab[0].shadowOffset = CGSize(width: 0, height: 4)
        circuit.frame = bounds
        slab.forEach(circuit.addSublayer)
        root.addSublayer(circuit)

        details.frame = bounds
        root.addSublayer(details)
        surface.frame = HeroArt.surfaceFrame
        brackets.frame = bounds
        details.addSublayer(surface)
        details.addSublayer(brackets)
        for (index, layer) in tail.enumerated() {
            layer.frame = bounds
            layer.fillColor = nil
            layer.lineWidth = 3.4
            layer.opacity = Float(pow(1 - Double(index) / Double(tail.count), 1.6) * 0.95)
            details.addSublayer(layer)
        }
        carShadow.backgroundColor = CGColor(gray: 0, alpha: 0.5)
        carShadow.cornerRadius = 4
        carShadow.bounds = CGRect(x: 0, y: 0, width: Self.carLength * 0.86, height: 9)
        for layer in [carShadow, carGlow, car] {
            layer.minificationFilter = .trilinear
            details.addSublayer(layer)
        }

        root.addSublayer(road.layer)
        root.addSublayer(display.layer)

        ground.frame = CGRect(x: 0, y: HeroLayout.timeline, width: bounds.width, height: bounds.height - HeroLayout.timeline)
        root.addSublayer(ground)
        timeline.backgroundColor = CGColor(gray: 1, alpha: 0.42)
        timeline.frame = CGRect(x: 0, y: HeroLayout.timeline - 0.5, width: bounds.width, height: 1.5)
        root.addSublayer(timeline)
        progress.backgroundColor = .white
        progress.cornerRadius = 0.75
        root.addSublayer(progress)

        ticks.frame = CGRect(x: HeroLayout.ticksStart, y: HeroLayout.ticksCentre - 10, width: 160, height: 20)
        root.addSublayer(ticks)
        root.addSublayer(gantry.layer)
    }

    // MARK: - Sky

    func show(_ sky: Sky) {
        func color(_ tone: Sky.Tone, _ part: Double = 1) -> CGColor { CGColor(srgbRed: tone.x * part, green: tone.y * part, blue: tone.z * part, alpha: 1) }
        self.sky.colors = [color(sky.top), color(sky.middle), color(sky.horizon)]
        // Below the road it is the same evening, only darker.
        ground.colors = [color(sky.horizon * 0.22 + Sky.Tone(0.022, 0.028, 0.042)), color(sky.horizon * 0.12 + Sky.Tone(0.020, 0.025, 0.038))]
        stars.opacity = Float(sky.night)
        road.light(sky.night)
    }

    /// How far the weekend has come, along the edge of the road
    func showProgress(_ width: CGFloat, opacity: Double) {
        progress.frame = CGRect(x: HeroLayout.margin, y: HeroLayout.timeline - 0.5, width: max(width, 0), height: 1.5)
        progress.opacity = width > 0 ? Float(opacity) : 0
    }

    // MARK: - Circuit

    /// - Parameter opacity: below 1 on the way to or from a circuit nobody has an outline of
    func showRoad(_ line: [Vector], opacity: Double) {
        circuit.opacity = Float(opacity)
        guard line != shownLine else { return }
        shownLine = line
        let path = Track.path(line)
        slab.forEach { $0.path = path }
    }

    /// What is drawn on the asphalt belongs to one circuit and isn't bent; it fades while the circuit changes.
    func showLap(_ lap: Lapped, on track: Track, trace: LapTrace, zones: [ClosedRange<Double>]) {
        guard shownLap != lap else { return }
        let isSameCircuit = shownLap?.circuit == lap.circuit
        shownLap = lap
        if let known = surfaces[lap] {
            surface.contents = known
        } else {
            if !isSameCircuit { surface.contents = nil }
            draw(lap, line: track.shape, speed: trace.speed, isUpdate: isSameCircuit)
        }
        brackets.sublayers = nil
        self.zones = zones.map { zone in
            let layer = CAShapeLayer()
            layer.frame = brackets.bounds
            layer.path = HeroArt.bracket(zone, beside: track.shape)
            layer.fillColor = nil
            layer.strokeColor = .white
            layer.lineWidth = 1.4
            layer.lineCap = .round
            layer.lineJoin = .round
            brackets.addSublayer(layer)
            return Zone(range: zone, layer: layer)
        }
    }

    /// Drawing takes longer than a frame may take, so it happens somewhere else.
    private func draw(_ lap: Lapped, line: [Vector], speed: [Double], isUpdate: Bool) {
        let scale = scale
        Task { [weak self] in
            let picture = await Task.detached(priority: .userInitiated) { HeroArt.surface(line, speed: speed, scale: scale) }.value
            guard let self, surfaces[lap] == nil else { return }
            if surfaces.count >= 8 { surfaces = surfaces.filter { $0.key == self.shownLap } }
            surfaces[lap] = picture
            guard shownLap == lap else { return }
            let fade = CATransition()
            fade.type = .fade
            fade.duration = isUpdate ? 0.35 : 0.12   // an update: the telemetry has arrived
            surface.add(fade, forKey: "arrival")
            surface.contents = picture
        }
    }

    /// - Parameters:
    ///   - visibility: 0 while the circuit is changing
    ///   - focus: 1 while the pointer is near the track: brighter line, larger car
    ///   - tail: how much of the lap it draws behind it; negative when it goes backwards
    ///   - isOpen: whether its wings are
    func showCar(_ kind: TeamCar, at position: Double, on track: Track, visibility: Double, focus: Double, tail length: Double,
                 isOpen: Bool, paint: Paint) {
        details.opacity = Float(visibility)
        guard visibility > 0 else { return }
        if kind != shownCar {
            let fade = CATransition()
            fade.type = .fade
            fade.duration = 0.25
            for layer in [car, carGlow] where shownCar != nil { layer.add(fade, forKey: "car") }
            shownCar = kind
            dress(kind)
        }
        if paint != shownTail {
            shownTail = paint
            tail.forEach { $0.strokeColor = paint.cgColor }
        }
        let shape = track.shape, size = 1 + 0.3 * focus
        let place = CGPoint(Lap.point(at: position, on: shape))
        let turn = CATransform3DScale(CATransform3DMakeRotation(Track.heading(at: position, on: shape), 0, 0, 1), size, size, 1)
        for layer in [car, carGlow, carShadow] {
            layer.position = place
            layer.transform = turn
        }
        // The light comes from above, wherever the car is heading.
        carShadow.position.y += 2.6 * size

        for (index, layer) in tail.enumerated() {
            let from = position - length * Double(index) / Double(tail.count)
            let to = position - length * Double(index + 1) / Double(tail.count)
            layer.path = abs(length) > 0.001 ? Self.piece(of: shape, from: from, to: to) : nil
        }
        for index in zones.indices {
            let zone = zones[index]
            let isInside = zone.range.contains(Lap.wrapped(position)) || zone.range.contains(Lap.wrapped(position) + 1)
            zone.layer.opacity = isInside ? 1 : 0.5
            guard zone.isLit != (isInside && isOpen) else { continue }
            zones[index].isLit.toggle()
            zone.layer.strokeColor = zones[index].isLit ? WingPaint.open.cgColor : .white
            zone.layer.lineWidth = zones[index].isLit ? 2 : 1.4
        }
    }

    private func dress(_ kind: TeamCar) {
        guard let pictures = CarPictures.of(kind), let top = pictures.top, let common = CarSheet.shared?.common else { return }
        let points = Self.carLength / common.topWidth
        car.contents = top
        car.bounds = CGRect(x: 0, y: 0, width: Self.carLength, height: common.topHeight * points)
        let margin = CGFloat(CarPictures.glowMargin) * Self.carLength / CGFloat(top.width)
        carGlow.contents = pictures.topGlow
        carGlow.bounds = car.bounds.insetBy(dx: -margin, dy: -margin)
    }

    func hideCar() { details.opacity = 0 }

    /// Past the first and the last round the circuit gives way a little.
    var shift: CGFloat = 0 {
        didSet {
            guard shift != oldValue else { return }
            circuit.transform = CATransform3DMakeTranslation(shift, 0, 0)
            details.transform = circuit.transform
        }
    }

    private static func piece(of line: [Vector], from: Double, to: Double) -> CGPath {
        let path = CGMutablePath()
        let steps = max(1, Int((abs(from - to) * Double(line.count)).rounded(.up)))
        for i in 0...steps {
            let point = CGPoint(Lap.point(at: from + (to - from) * Double(i) / Double(steps), on: line))
            if i == 0 { path.move(to: point) } else { path.addLine(to: point) }
        }
        return path
    }

    // MARK: - Season

    /// One tick for every round. They rise around the round on the screen, and follow the fingers from one to the next.
    /// - Parameters:
    ///   - position: 0 is the first round of the season
    ///   - current: the next Grand Prix, in red, so that there is a way back
    func showTicks(count: Int, position: Double, current: Int?, opacity: Double, focus: Double) {
        while tickLayers.count < count {
            let tick = CALayer()
            tick.cornerRadius = 0.75
            ticks.addSublayer(tick)
            tickLayers.append(tick)
        }
        ticks.opacity = Float(opacity)
        for (index, tick) in tickLayers.enumerated() {
            tick.isHidden = index >= count
            guard index < count else { continue }
            let near = exp(-pow((Double(index) - position) / 1.1, 2))
            let height = 5 + 8 * near
            tick.frame = CGRect(x: CGFloat(index) * HeroLayout.ticksPitch, y: 10 - height / 2, width: 1.5, height: height)
            if index == current {
                tick.backgroundColor = CGColor(srgbRed: 1, green: 0.32, blue: 0.27, alpha: 1)
                tick.opacity = 1
            } else {
                tick.backgroundColor = .white
                tick.opacity = Float(min(0.34 + 0.12 * focus + 0.62 * near, 1))
            }
        }
    }
}
