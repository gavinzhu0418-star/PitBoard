import AppKit

/// Measures of the cars' pictures, written along with them. Lengths are metres from the upper left corner of the side
/// view. The camera looks along the road without perspective, so a step forwards, to the left or upwards is as long
/// everywhere on it: that is `x`, `y` and `z`.
struct CarSheet: Decodable {
    struct Common: Decodable {
        let pixels: Double, width: Double, height: Double
        /// Of the rear wing, from closed to open
        let states: Int
        let shadowWidth: Double, shadowHeight: Double, topWidth: Double, topHeight: Double
    }

    struct Car: Decodable {
        /// The part of the picture that changes with the rear wing: x, y, width and height in pixels
        let rear: [Int]
        let x: [Double], y: [Double], z: [Double], ground: [Double]
        let frontWheel: [Double], frontWheelRadius: Double
        let rearWheel: [Double], rearWheelRadius: Double
        let shadow: [Double], lamp: [Double]
        /// Where the air meets the rear wing, in metres above the road
        let wingHeight: Double

        /// Metres forwards, to the left and up from the middle of the car on the ground, in points on the picture
        func point(_ forwards: Double, _ left: Double, _ up: Double) -> Vector {
            Vector(ground[0] + forwards * x[0] + left * y[0] + up * z[0],
                   ground[1] + forwards * x[1] + left * y[1] + up * z[1]) * HeroLayout.carScale
        }
    }

    let common: Common
    let ferrari: Car, mercedes: Car, redbull: Car, mclaren: Car

    subscript(car: TeamCar) -> Car {
        switch car {
        case .ferrari: ferrari
        case .mercedes: mercedes
        case .redbull: redbull
        case .mclaren: mclaren
        }
    }

    static let shared: CarSheet? = {
        guard let url = Bundle.main.url(forResource: "cars", withExtension: "json"), let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(CarSheet.self, from: data)
    }()
}

/// All pictures of one car
@MainActor
final class CarPictures {
    let sheet: CarSheet.Car
    let frontWheel: CGImage?
    let rearWheel: CGImage?
    let shadow: CGImage?
    /// From above, and a light in the team's colour around it: some of these cars are as dark as the road.
    let top: CGImage?
    let topGlow: CGImage?

    private let side: CGImage
    private let rearWing: CGImage?

    private static var loaded: [TeamCar: CarPictures] = [:]
    static let glowMargin = 14

    static func of(_ car: TeamCar) -> CarPictures? {
        if let known = loaded[car] { return known }
        let pictures = CarPictures(car)
        loaded[car] = pictures
        return pictures
    }

    private init?(_ car: TeamCar) {
        func picture(_ name: String) -> CGImage? { Art.named("\(car.rawValue)-\(name)") }
        guard let sheet = CarSheet.shared, let side = picture("side") else { return nil }
        self.sheet = sheet[car]
        self.side = side
        rearWing = picture("rear")
        frontWheel = picture("wheel-front")
        rearWheel = picture("wheel-rear")
        shadow = picture("shadow")
        let top = picture("top")
        self.top = top
        let margin = Self.glowMargin
        topGlow = top.flatMap { top in
            Art.canvas(top.width + margin * 2, top.height + margin * 2) { context in
                for (blur, alpha) in [(4.0, 1.0), (4, 1), (13, 0.95)] {
                    context.setShadow(offset: .zero, blur: blur, color: car.paint.cgColor.copy(alpha: alpha))
                    context.draw(top, in: CGRect(x: margin, y: margin, width: top.width, height: top.height))
                }
            }
        }
    }

    /// The car from the side. Its rear wing is somewhere between closed, 0, and open, the last of the sheet's states.
    func side(rear state: Int) -> CGImage {
        let part = sheet.rear
        guard state > 0, let frame = rearWing?.cropping(to: CGRect(x: 0, y: (state - 1) * part[3], width: part[2], height: part[3])) else { return side }
        let height = side.height
        return Art.canvas(side.width, height) { context in
            context.setBlendMode(.copy)
            context.draw(side, in: CGRect(x: 0, y: 0, width: side.width, height: height))
            context.draw(frame, in: CGRect(x: part[0], y: height - part[1] - part[3], width: part[2], height: part[3]))
        } ?? side
    }
}

/// The large car on the road
@MainActor
final class LargeCar {
    /// What it is doing at the moment
    struct Moment {
        /// 0 is closed, 1 is open. The front wing of these cars doesn't move.
        var rearWing = 0.0
        /// Radians
        var wheels = 0.0
        /// 0 while the spokes can be told apart, 1 once they are too fast for that
        var blur = 0.0
        /// How much the brakes glow
        var heat = 0.0
        /// The red light at the rear wing
        var lamp = 0.0
        /// 1 when the motor drives the car, -1 when it charges the battery
        var flow = 0.0
        /// How far the energy has come on its way between the two, in points
        var phase = 0.0
        /// The floor touches the road.
        var isSparking = false
        /// How fast the air comes over it, 0...1; below 0 when the car goes backwards
        var air = 0.0
        /// Since the last moment
        var seconds = 0.0
    }

    let car: TeamCar
    let layer = CALayer()

    private let pictures: CarPictures
    private let body = CALayer()
    private let lamp = CALayer()
    private var wheels: [Wheel] = []
    private let current = Current()
    private let sparks: Sparks
    private let air: Air
    private var shownWing = -1
    private let states: Double

    private struct Wheel {
        let sharp = CALayer()
        let blurred = CALayer()
        let glow = CALayer()
        /// From the flat wheel onto the picture
        let slant: CGAffineTransform
        let warmth: Double
    }

    init?(_ car: TeamCar, scale: CGFloat) {
        guard let pictures = CarPictures.of(car), let common = CarSheet.shared?.common else { return nil }
        self.car = car
        self.pictures = pictures
        states = Double(common.states - 1)
        let sheet = pictures.sheet, points = HeroLayout.carScale
        sparks = Sparks(from: sheet.point(-1.2, -0.3, 0.01), to: sheet.point(-2.1, -0.3, 0.01), scale: scale)
        air = Air(over: sheet, scale: scale)
        let size = CGSize(width: common.width * points, height: common.height * points)
        layer.anchorPoint = .zero
        layer.bounds = CGRect(origin: .zero, size: size)

        let shadow = CALayer()
        shadow.contents = pictures.shadow
        shadow.bounds = CGRect(x: 0, y: 0, width: common.shadowWidth * points, height: common.shadowHeight * points)
        shadow.position = CGPoint(x: sheet.shadow[0] * points, y: sheet.shadow[1] * points)
        layer.addSublayer(shadow)
        body.frame = CGRect(x: 0, y: 0, width: Double(pictures.side(rear: 0).width) / common.pixels * points, height: size.height)
        layer.addSublayer(body)
        layer.addSublayer(sparks.layer)

        let hot = Self.hotBrake(scale: scale)
        for (picture, centre, radius, warmth) in [(pictures.rearWheel, sheet.rearWheel, sheet.rearWheelRadius, 0.45),
                                                  (pictures.frontWheel, sheet.frontWheel, sheet.frontWheelRadius, 1.0)] {
            let wheel = Wheel(slant: CGAffineTransform(a: sheet.x[0], b: sheet.x[1], c: -sheet.z[0], d: -sheet.z[1], tx: 0, ty: 0), warmth: warmth)
            for (part, half) in [(wheel.sharp, 0.0), (wheel.blurred, 0.5)] {
                part.contents = picture
                part.contentsRect = CGRect(x: half, y: 0, width: 0.5, height: 1)
                part.bounds = CGRect(x: 0, y: 0, width: radius * 2 * points, height: radius * 2 * points)
                part.minificationFilter = .trilinear
            }
            wheel.glow.contents = hot
            wheel.glow.bounds = CGRect(x: 0, y: 0, width: radius * 1.36 * points, height: radius * 1.36 * points)
            wheel.glow.setAffineTransform(wheel.slant)
            for part in [wheel.sharp, wheel.blurred, wheel.glow] {
                part.position = CGPoint(x: centre[0] * points, y: centre[1] * points)
                layer.addSublayer(part)
            }
            wheel.glow.opacity = 0
            wheels.append(wheel)
        }

        current.lay(along: [(0.35, -0.74, 0.07), (-1.10, -0.75, 0.07), (-1.42, -0.79, 0.11), (-1.62, -0.83, 0.20)].map { sheet.point($0.0, $0.1, $0.2) })
        layer.addSublayer(current.layer)

        lamp.contents = Self.rearLamp(scale: scale)
        lamp.bounds = CGRect(x: 0, y: 0, width: 44, height: 44)
        lamp.position = CGPoint(x: sheet.lamp[0] * points, y: sheet.lamp[1] * points)
        lamp.opacity = 0
        layer.addSublayer(lamp)

        layer.addSublayer(air.layer)
        show(Moment())
    }

    func show(_ moment: Moment) {
        let wing = Int((min(max(moment.rearWing, 0), 1) * states).rounded())
        if shownWing != wing {
            shownWing = wing
            body.contents = pictures.side(rear: wing)
        }
        air.advance(by: moment.seconds, speed: moment.air, wing: moment.rearWing)
        for wheel in wheels {
            let turned = CGAffineTransform(rotationAngle: moment.wheels).concatenating(wheel.slant)
            wheel.sharp.setAffineTransform(turned)
            wheel.blurred.setAffineTransform(turned)
            wheel.blurred.opacity = Float(moment.blur)
            wheel.glow.opacity = Float(moment.heat * wheel.warmth)
        }
        lamp.opacity = Float(moment.lamp)
        current.show(moment.flow, phase: moment.phase)
        sparks.advance(by: moment.seconds, isOn: moment.isSparking)
    }

    /// Red-hot discs behind the spokes
    private static func hotBrake(scale: CGFloat) -> CGImage? {
        let size: CGFloat = 26
        return HeroArt.draw(CGSize(width: size, height: size), scale: scale) { context in
            func colour(_ green: Double, _ blue: Double, _ alpha: Double) -> CGColor { CGColor(srgbRed: 1, green: green, blue: blue, alpha: alpha) }
            HeroArt.shade(context, [(0, colour(0.30, 0.06, 0.18)), (0.36, colour(0.30, 0.06, 0.25)), (0.6, colour(0.44, 0.11, 0.85)), (1, colour(0.22, 0.03, 0))],
                          centre: CGPoint(x: size / 2, y: size / 2), radius: size / 2)
        }
    }

    /// A strip of red diodes, and the haze around it
    private static func rearLamp(scale: CGFloat) -> CGImage? {
        HeroArt.draw(CGSize(width: 44, height: 44), scale: scale) { context in
            func red(_ green: Double, _ alpha: Double) -> CGColor { CGColor(srgbRed: 1, green: green, blue: green * 0.7, alpha: alpha) }
            HeroArt.shade(context, [(0, red(0.20, 0.95)), (0.2, red(0.12, 0.52)), (0.5, red(0.07, 0.16)), (1, red(0.04, 0))],
                          centre: CGPoint(x: 22, y: 22), radius: 22)
            context.setFillColor(red(0.66, 1))
            context.addPath(CGPath(roundedRect: CGRect(x: 21.1, y: 16.5, width: 1.8, height: 11), cornerWidth: 0.9, cornerHeight: 0.9, transform: nil))
            context.fillPath()
        }
    }
}

/// The air over the rear wing. The closed flap throws it upwards; that presses the car onto the road and holds it back.
/// Below the open one it goes straight through.
@MainActor
private final class Air {
    let layer = CALayer()

    private struct Streak {
        let lane: Int
        /// How far its head has come, in points
        var way: Double
        /// One picture cut into pieces, from the head to the end, so that it can bend
        let pieces: [CALayer]
    }

    /// Metres to the left of the middle, and above the others
    private static let lanes = [(-0.36, 0.00), (-0.22, 0.02), (-0.06, 0.00), (0.10, 0.03), (0.26, 0.01), (0.38, 0.03)]
    /// Metres forwards from the middle of the car, and above the road when the wing is one metre high
    private static let closed = [(-0.95, 1.03), (-1.55, 0.99), (-2.05, 0.96), (-2.42, 1.00), (-2.68, 1.15), (-2.94, 1.31), (-3.20, 1.45)]
    private static let open = [(-0.95, 1.03), (-1.55, 0.99), (-2.05, 0.95), (-2.42, 0.93), (-2.80, 0.95), (-3.20, 0.97), (-3.60, 0.99)]
    private static let steps = 48
    private static let streakCount = 11
    private static let pieceCount = 5
    private static let pieceLength = 7.2
    private static let height = 2.0

    /// Lane by lane, `steps` + 1 points at the same distance from each other
    private let closedPaths: [[Vector]]
    private let openPaths: [[Vector]]
    private let length: Double
    private var streaks: [Streak] = []

    /// Thin smoke, as in a wind tunnel: it shows the way of the air between two streaks as well.
    private let smoke = CAGradientLayer()
    private let smokeLines = CAShapeLayer()
    private var smokeWing = -1.0

    init(over sheet: CarSheet.Car, scale: CGFloat) {
        let picture = Self.picture(scale: scale)
        func lay(_ line: [(Double, Double)]) -> [[Vector]] {
            Self.lanes.map { left, up in Self.smooth(line.map { sheet.point($0.0, left, $0.1 + up + sheet.wingHeight - 1) }) }
        }
        closedPaths = lay(Self.closed)
        openPaths = lay(Self.open)
        let paths = closedPaths + openPaths
        length = paths.reduce(0) { sum, path in sum + zip(path, path.dropFirst()).reduce(0) { $0 + ($1.1 - $1.0).length } } / Double(paths.count)

        let points = paths.joined(), left = points.map(\.x).min() ?? 0, right = points.map(\.x).max() ?? 0
        let top = points.map(\.y).min() ?? 0, bottom = points.map(\.y).max() ?? 0
        smoke.frame = CGRect(x: left, y: top, width: right - left, height: bottom - top).insetBy(dx: 0, dy: -3)
        // Thickest at the wing
        smoke.startPoint = CGPoint(x: 0, y: 0.5)
        smoke.endPoint = CGPoint(x: 1, y: 0.5)
        smoke.colors = [0, 0.30, 0.34, 0.16, 0].map { CGColor(gray: 1, alpha: $0) }
        smoke.locations = [0.06, 0.34, 0.48, 0.72, 1]
        smokeLines.frame = smoke.bounds
        smokeLines.fillColor = nil
        smokeLines.strokeColor = .white
        smokeLines.lineWidth = 1.1
        smokeLines.contentsScale = scale
        smoke.mask = smokeLines
        layer.addSublayer(smoke)
        for index in 0..<Self.streakCount {
            let pieces = (0..<Self.pieceCount).map { piece -> CALayer in
                let part = CALayer()
                part.bounds = CGRect(x: 0, y: 0, width: Self.pieceLength, height: Self.height)
                part.contents = picture
                part.contentsRect = CGRect(x: Double(piece) / Double(Self.pieceCount), y: 0, width: 1 / Double(Self.pieceCount), height: 1)
                part.opacity = 0
                layer.addSublayer(part)
                return part
            }
            streaks.append(Streak(lane: index % Self.lanes.count, way: HeroArt.random(index, 31) * (length + Self.streakLength), pieces: pieces))
        }
        layer.opacity = 0
    }

    private static var streakLength: Double { Double(pieceCount) * pieceLength }

    private static func picture(scale: CGFloat) -> CGImage? {
        HeroArt.draw(CGSize(width: streakLength, height: height), scale: scale) { context in
            let colors = [0.15, 1, 0.62, 0.24, 0].map { CGColor(gray: 1, alpha: $0) }
            guard let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors as CFArray, locations: [0, 0.05, 0.3, 0.6, 1]) else { return }
            // Pointed at the end
            context.addLines(between: [CGPoint(x: 0, y: height / 2 - 0.6), CGPoint(x: streakLength, y: height / 2 - 0.2),
                                       CGPoint(x: streakLength, y: height / 2 + 0.2), CGPoint(x: 0, y: height / 2 + 0.6)])
            context.closePath()
            context.clip()
            context.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: streakLength, y: 0), options: [])
        }
    }

    func advance(by seconds: Double, speed: Double, wing: Double) {
        layer.opacity = Float(min(abs(speed) * 1.3, 1) * 0.7)
        guard speed != 0 else { return }
        if wing != smokeWing {
            smokeWing = wing
            let path = CGMutablePath(), origin = Vector(smoke.frame.minX, smoke.frame.minY)
            for lane in Self.lanes.indices.filter({ $0.isMultiple(of: 2) }) + [Self.lanes.count - 1] {
                path.addLines(between: (0...Self.steps).map { CGPoint(place(Double($0) / Double(Self.steps), lane: lane, wing: wing) - origin) })
            }
            smokeLines.path = path
        }
        let round = length + Self.streakLength
        for index in streaks.indices {
            streaks[index].way += speed * 480 * seconds
            if streaks[index].way > round { streaks[index].way -= round } else if streaks[index].way < 0 { streaks[index].way += round }
            show(streaks[index], wing: wing)
        }
    }

    private func show(_ streak: Streak, wing: Double) {
        for (index, piece) in streak.pieces.enumerated() {
            let head = streak.way - Double(index) * Self.pieceLength, end = head - Self.pieceLength
            guard end > 0, head < length else {
                piece.opacity = 0
                continue
            }
            let from = place(end / length, lane: streak.lane, wing: wing), to = place(head / length, lane: streak.lane, wing: wing)
            let part = (head + end) / 2 / length
            piece.position = CGPoint((from + to) * 0.5)
            // The picture has its head on the left, where the air goes. A little longer than it is, so that there are no gaps.
            let way = to - from
            piece.setAffineTransform(CGAffineTransform(rotationAngle: atan2(way.y, way.x) + .pi).scaledBy(x: way.length / Self.pieceLength * 1.02, y: 1))
            // It comes out of nothing in front of the wing and dissolves behind it.
            piece.opacity = Float(min(part / 0.18, 1, (1 - part) / 0.34))
        }
    }

    private func place(_ part: Double, lane: Int, wing: Double) -> Vector {
        let at = min(max(part, 0), 1) * Double(Self.steps), index = min(Int(at), Self.steps - 1), rest = at - Double(index)
        func point(_ path: [Vector]) -> Vector { path[index] + (path[index + 1] - path[index]) * rest }
        let closed = point(closedPaths[lane])
        return closed + (point(openPaths[lane]) - closed) * wing
    }

    /// A curve through the points (Catmull-Rom), then points on it that are equally far apart
    private static func smooth(_ points: [Vector]) -> [Vector] {
        let last = points.count - 1
        let before: Vector = points[0] * 2 - points[1], after: Vector = points[last] * 2 - points[last - 1]
        let all: [Vector] = [before] + points + [after]
        var curve: [Vector] = []
        for i in 1..<(all.count - 2) {
            for step in 0..<16 {
                let t = Double(step) / 16, square = t * t, cube = t * t * t
                let first: Vector = all[i - 1] * (square - 0.5 * t - 0.5 * cube)
                let second: Vector = all[i] * (1 - 2.5 * square + 1.5 * cube)
                let third: Vector = all[i + 1] * (0.5 * t + 2 * square - 1.5 * cube)
                let fourth: Vector = all[i + 2] * (0.5 * cube - 0.5 * square)
                curve.append(first + second + third + fourth)
            }
        }
        curve.append(points[last])
        var ways = [0.0]
        for (from, to) in zip(curve, curve.dropFirst()) { ways.append(ways[ways.count - 1] + (to - from).length) }
        var index = 0
        return (0...steps).map { step in
            let way = ways[ways.count - 1] * Double(step) / Double(steps)
            while index < curve.count - 2, ways[index + 1] < way { index += 1 }
            let part = min((way - ways[index]) / max(ways[index + 1] - ways[index], 1e-6), 1)
            return curve[index] + (curve[index + 1] - curve[index]) * part
        }
    }
}

/// The energy on its way between the battery, in the middle of the car, and the motor at the rear wheels
@MainActor
private final class Current {
    let layer = CALayer()

    private let lines = [(7.0, 0.16), (4.6, 0.26), (2.2, 0.95)].map { style -> CAShapeLayer in
        let line = CAShapeLayer()
        line.fillColor = nil
        line.lineCap = .round
        line.lineJoin = .round
        line.lineWidth = style.0
        line.opacity = Float(style.1)
        return line
    }
    private let pulses = (0..<5).map { _ -> CALayer in
        let pulse = CALayer()
        pulse.bounds = CGRect(x: 0, y: 0, width: 8, height: 2.2)
        pulse.cornerRadius = 1.1
        pulse.backgroundColor = .white
        return pulse
    }
    private var points: [Vector] = []
    private var length = 0.0
    private var isDeploying: Bool?

    func lay(along points: [Vector]) {
        self.points = points
        length = zip(points, points.dropFirst()).reduce(0) { $0 + ($1.1 - $1.0).length }
        let path = CGMutablePath()
        path.addLines(between: points.map { CGPoint($0) })
        lines.forEach { $0.path = path }
        lines.forEach(layer.addSublayer)
        pulses.forEach(layer.addSublayer)
        layer.opacity = 0
    }

    func show(_ flow: Double, phase: Double) {
        layer.opacity = Float(min(abs(flow), 1))
        guard abs(flow) > 0.01 else { return }
        if isDeploying != (flow > 0) {
            isDeploying = flow > 0
            lines.forEach { $0.strokeColor = (flow > 0 ? EnergyPaint.deploy : EnergyPaint.recharge).cgColor }
        }
        // The line begins at the battery. What it gives runs to the wheels, what it gets comes from there.
        for (index, pulse) in pulses.enumerated() {
            let way = (Double(index) / Double(pulses.count) + phase / length).truncatingRemainder(dividingBy: 1)
            let part = way < 0 ? way + 1 : way
            let (point, angle) = place(at: part * length)
            pulse.position = CGPoint(point)
            pulse.setAffineTransform(CGAffineTransform(rotationAngle: angle))
            pulse.opacity = Float(min(part, 1 - part, 0.12) / 0.12)
        }
    }

    private func place(at distance: Double) -> (Vector, Double) {
        var rest = distance
        for (from, to) in zip(points, points.dropFirst()) {
            let piece = to - from
            if rest <= piece.length { return (from + piece * (rest / max(piece.length, 0.001)), atan2(piece.y, piece.x)) }
            rest -= piece.length
        }
        return (points.last ?? .zero, 0)
    }
}

/// Titanium from the skids under the floor, ground off by the road: away from the car, up a little, and down again
@MainActor
private final class Sparks {
    let layer = CALayer()

    private struct Spark {
        let layer: CALayer
        var place = Vector.zero
        var speed = Vector.zero
        var age = 0.0
        /// Seconds; 0 while it isn't there
        var life = 0.0
        var size = 1.0
    }

    private var sparks: [Spark] = []
    private let front: Vector
    private let rear: Vector
    private var count = 0
    private var due = 0.0

    init(from front: Vector, to rear: Vector, scale: CGFloat) {
        self.front = front
        self.rear = rear
        let picture = Self.picture(scale: scale)
        for _ in 0..<44 {
            let spark = CALayer()
            spark.contents = picture
            spark.bounds = CGRect(x: 0, y: 0, width: 14, height: 2.4)
            spark.isHidden = true
            layer.addSublayer(spark)
            sparks.append(Spark(layer: spark))
        }
    }

    func advance(by seconds: Double, isOn: Bool) {
        due = isOn ? due + seconds * 190 : 0
        for index in sparks.indices {
            if sparks[index].life == 0 {
                guard due >= 1 else { continue }
                due -= 1
                strike(&sparks[index])
                continue
            }
            sparks[index].age += seconds
            guard sparks[index].age < sparks[index].life else {
                sparks[index].life = 0
                sparks[index].layer.isHidden = true
                continue
            }
            sparks[index].speed.y += 620 * seconds
            sparks[index].place += sparks[index].speed * seconds
            if sparks[index].place.y > rear.y + 4 {   // the road
                sparks[index].place.y = rear.y + 4
                sparks[index].speed.y *= -0.4
            }
            show(sparks[index])
        }
        due = min(due, 3)
    }

    private func strike(_ spark: inout Spark) {
        count += 1
        func random(_ kind: Int) -> Double { HeroArt.random(count, kind) }
        spark.place = front + (rear - front) * random(21)
        spark.speed = Vector(-(260 + 520 * random(22)), -(12 + 120 * random(23) * random(24)))
        spark.age = 0
        spark.life = 0.10 + 0.32 * random(25)
        spark.size = 0.35 + 0.65 * random(26)
        spark.layer.isHidden = false
        show(spark)
    }

    private func show(_ spark: Spark) {
        let left = 1 - spark.age / spark.life
        spark.layer.position = CGPoint(spark.place)
        spark.layer.opacity = Float(min(left * 1.6, 1))
        spark.layer.setAffineTransform(CGAffineTransform(rotationAngle: atan2(spark.speed.y, spark.speed.x)).scaledBy(x: spark.size, y: 0.45 + 0.4 * spark.size))
    }

    /// White-hot at its head, which points to the right
    private static func picture(scale: CGFloat) -> CGImage? {
        HeroArt.draw(CGSize(width: 14, height: 2.4), scale: scale) { context in
            let colors = [CGColor(srgbRed: 1, green: 0.30, blue: 0.04, alpha: 0), CGColor(srgbRed: 1, green: 0.55, blue: 0.14, alpha: 0.9), CGColor(srgbRed: 1, green: 0.96, blue: 0.80, alpha: 1)]
            guard let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors as CFArray, locations: [0, 0.6, 1]) else { return }
            context.addPath(CGPath(roundedRect: CGRect(x: 0, y: 0, width: 14, height: 2.4), cornerWidth: 1.2, cornerHeight: 1.2, transform: nil))
            context.clip()
            context.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 14, y: 0), options: [])
        }
    }
}
