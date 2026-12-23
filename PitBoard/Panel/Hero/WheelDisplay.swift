import AppKit

/// The display of a steering wheel: shift lights, speed and gear, whether DRS is open, and what the battery does
@MainActor
final class WheelDisplay {
    struct Values: Equatable {
        /// km/h
        var speed = 0
        var gear = 1
        /// How many of the fifteen lights are on
        var lights = 0
        /// The flap of the rear wing: 0 is closed, 1 is open
        var wing = 0.0
        /// 0...1
        var charge = 0.5
        var flow = CarSystems.Flow.resting
        /// Shown for a moment instead of DRS: which car this is
        var message: String?
    }

    let layer = CALayer()

    private static let size = HeroLayout.display.size
    private static let lightCount = 15
    /// Left edge of everything on the right half
    private static let column: CGFloat = 119
    /// Ten cells of the battery
    private static let cell = CGSize(width: 4, height: 7), cellPitch: CGFloat = 5.3
    private static let cells = CGSize(width: cellPitch * 9 + cell.width, height: cell.height)
    private static let cellTop: CGFloat = 42

    private let scale: CGFloat
    private var shown: Values?
    private let speed: Digits
    private let gear: Digits
    private var lamps: [CALayer] = []
    private let lampImages: [CGImage?]
    private let wing: WingLamp
    private let message = CALayer()
    private let label = CALayer()
    private let level = CALayer()
    private let levelCells = CALayer()
    private var texts: [String: CGImage] = [:]
    private var cellImages: [CarSystems.Flow: CGImage] = [:]

    init(scale: CGFloat) {
        self.scale = scale
        let font = NSFont.monospacedDigitSystemFont(ofSize: 24, weight: .bold)
        let digits = (0...9).map { HeroArt.text("\($0)", font: font, color: .white, scale: scale) }
        speed = Digits(digits, count: 3, scale: scale)
        gear = Digits(digits, count: 1, scale: scale)
        wing = WingLamp(scale: scale)
        lampImages = [nil, Paint(0x29EB61), Paint(0xFF3329), Paint(0x5C85FF)].map { Self.lamp($0, scale: scale) }

        layer.frame = HeroLayout.display
        layer.contents = Self.housing(scale: scale)
        for i in 0..<Self.lightCount {
            let lamp = CALayer()
            lamp.bounds = CGRect(x: 0, y: 0, width: 16, height: 16)
            lamp.position = CGPoint(x: 17 + CGFloat(i) * (Self.size.width - 34) / CGFloat(Self.lightCount - 1), y: 10)
            layer.addSublayer(lamp)
            lamps.append(lamp)
        }
        speed.layer.position = CGPoint(x: 64, y: 15.5)
        gear.layer.position = CGPoint(x: 97, y: 15.5)
        layer.addSublayer(speed.layer)
        layer.addSublayer(gear.layer)

        wing.layer.position = CGPoint(x: Self.column - 6, y: 19.5)
        layer.addSublayer(wing.layer)
        message.anchorPoint = .zero
        label.anchorPoint = .zero
        layer.addSublayer(message)
        layer.addSublayer(label)

        // The cells light up as far as the clip over them reaches.
        level.anchorPoint = .zero
        level.position = CGPoint(x: Self.column, y: Self.cellTop)
        level.masksToBounds = true
        levelCells.frame = CGRect(origin: .zero, size: Self.cells)
        level.addSublayer(levelCells)
        layer.addSublayer(level)
    }

    func show(_ values: Values) {
        guard values != shown else { return }
        let before = shown
        shown = values
        speed.show(values.speed)
        gear.show(values.gear)
        if values.lights != before?.lights {
            for (index, lamp) in lamps.enumerated() {
                let isOn = index < values.lights
                if before == nil || isOn != (index < before!.lights) { lamp.contents = lampImages[isOn ? 1 + index / 5 : 0] }
            }
        }
        wing.show(open: values.wing)
        if values.message != before?.message {
            wing.layer.isHidden = values.message != nil
            message.isHidden = values.message == nil
            if let name = values.message { put(name, on: message, x: Self.column, baseline: 32, color: .white) }
        }
        if values.flow != before?.flow || before == nil {
            let (text, color): (String, NSColor) = switch values.flow {
            case .deploying: ("Deploy", Self.color(EnergyPaint.deploy))
            case .recharging: ("Recharge", Self.color(EnergyPaint.recharge))
            case .resting: ("Battery", NSColor(white: 1, alpha: 0.62))
            }
            put(text, on: label, x: Self.column + 58, baseline: 49, color: color)
            levelCells.contents = cells(values.flow)
        }
        if values.charge != before?.charge {
            level.bounds = CGRect(x: 0, y: 0, width: Self.cells.width * min(max(values.charge, 0), 1), height: Self.cells.height)
        }
    }

    private func put(_ text: String, on layer: CALayer, x: CGFloat, baseline: CGFloat, color: NSColor) {
        let font = NSFont.systemFont(ofSize: 11, weight: .semibold)
        let image = texts[text] ?? HeroArt.text(text, font: font, color: color, scale: scale)
        texts[text] = image
        layer.contents = image
        guard let image else { return }
        layer.frame = CGRect(x: x - 1, y: (baseline - font.ascender).rounded(), width: CGFloat(image.width) / scale, height: CGFloat(image.height) / scale)
    }

    private func cells(_ flow: CarSystems.Flow) -> CGImage? {
        if let known = cellImages[flow] { return known }
        let image = Self.cellRow(flow == .deploying ? EnergyPaint.deploy.cgColor : flow == .recharging ? EnergyPaint.recharge.cgColor
            : CGColor(srgbRed: 0.86, green: 0.88, blue: 0.91, alpha: 1), scale: scale)
        cellImages[flow] = image
        return image
    }

    // MARK: - Pictures

    private static func color(_ paint: Paint) -> NSColor { NSColor(srgbRed: paint.red, green: paint.green, blue: paint.blue, alpha: 1) }

    private static func cellRow(_ color: CGColor, scale: CGFloat) -> CGImage? {
        HeroArt.draw(cells, scale: scale) { context in
            context.setFillColor(color)
            for i in 0..<10 { context.fill(CGRect(origin: CGPoint(x: CGFloat(i) * cellPitch, y: 0), size: cell)) }
        }
    }

    /// Everything that never changes
    private static func housing(scale: CGFloat) -> CGImage? {
        HeroArt.draw(size, scale: scale) { context in
            func gray(_ red: Double, _ green: Double, _ blue: Double, _ alpha: Double) -> CGColor { CGColor(srgbRed: red, green: green, blue: blue, alpha: alpha) }
            let shape = CGPath(roundedRect: CGRect(origin: .zero, size: size).insetBy(dx: 0.4, dy: 0.4), cornerWidth: 11, cornerHeight: 11, transform: nil)
            context.saveGState()
            context.addPath(shape)
            context.clip()
            let colors = [gray(0.150, 0.155, 0.170, 0.94), gray(0.055, 0.058, 0.068, 0.95), gray(0.022, 0.024, 0.032, 0.96)]
            if let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors as CFArray, locations: [0, 0.1, 1]) {
                context.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 0, y: size.height), options: [])
            }
            context.restoreGState()
            context.addPath(shape)
            context.setStrokeColor(CGColor(gray: 1, alpha: 0.17))
            context.setLineWidth(0.8)
            context.strokePath()
            context.setFillColor(CGColor(gray: 1, alpha: 0.15))
            context.fill(CGRect(x: 106.5, y: 21, width: 0.75, height: 27))
            for i in 0..<10 { context.fill(CGRect(origin: CGPoint(x: column + CGFloat(i) * cellPitch, y: cellTop), size: cell)) }
            context.setFillColor(CGColor(gray: 1, alpha: 0.36))
            context.fill(CGRect(x: column + cells.width + 0.9, y: cellTop + 1.9, width: 1.5, height: 3.2))

            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: true)
            let font = NSFont.systemFont(ofSize: 9.5, weight: .medium)
            for (text, right) in [("km/h", 63.0), ("gear", 97.5)] {
                let label = NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: NSColor(white: 1, alpha: 0.64)])
                label.draw(at: CGPoint(x: right - label.size().width, y: 50 - font.ascender))
            }
            NSGraphicsContext.restoreGraphicsState()
        }
    }

    /// One shift light, off or in its colour
    private static func lamp(_ paint: Paint?, scale: CGFloat) -> CGImage? {
        HeroArt.draw(CGSize(width: 16, height: 16), scale: scale) { context in
            let centre = CGPoint(x: 8, y: 8)
            if let paint {
                HeroArt.shade(context, [(0, paint.cgColor.copy(alpha: 0.62)!), (0.45, paint.cgColor.copy(alpha: 0.2)!), (1, paint.cgColor.copy(alpha: 0)!)], centre: centre, radius: 8)
            }
            context.setFillColor(paint?.cgColor ?? CGColor(srgbRed: 0.21, green: 0.215, blue: 0.235, alpha: 1))
            context.fillEllipse(in: CGRect(x: 5.9, y: 5.9, width: 4.2, height: 4.2))
        }
    }
}

/// DRS: a rear wing from the side, as the car has it, and the word for it. Open, it is lit in green; closed, it is dark.
@MainActor
private final class WingLamp {
    let layer = CALayer()

    private static let height: CGFloat = 16.5
    private static let font = NSFont.systemFont(ofSize: 11, weight: .semibold)
    /// Left edge of the words; the wing is before them.
    private static let indent: CGFloat = 24

    private let plate = CALayer()
    private let light = CALayer()
    private let haze = CALayer()
    /// It turns around its rear edge, at the top; the car drives to the right.
    private let flap = CALayer()
    /// The lower part, which doesn't move
    private let plane = CALayer()
    private let closedWords = CALayer()
    private let openWords = CALayer()
    /// The two words, as wide as they are
    private var widths: (closed: CGFloat, open: CGFloat) = (0, 0)
    private var shown: Double?

    init(scale: CGFloat) {
        haze.contents = HeroArt.glow(WingPaint.open, strength: 0.34, size: CGSize(width: 150, height: 52), scale: scale)
        haze.bounds = CGRect(x: 0, y: 0, width: 150, height: 52)
        plate.backgroundColor = CGColor(gray: 1, alpha: 0.12)
        light.backgroundColor = WingPaint.open.cgColor
        for part in [haze, plate, light] { layer.addSublayer(part) }
        for part in [plate, light] {
            part.anchorPoint = .zero
            part.cornerRadius = 5
            part.cornerCurve = .continuous
        }
        for (part, length, rear, angle) in [(flap, 8.8, CGPoint(x: 6.8, y: 4.3), 0), (plane, 8.0, CGPoint(x: 12.0, y: 11.4), 0.17)] {
            part.bounds = CGRect(x: 0, y: 0, width: length, height: 1.9)
            part.cornerRadius = 0.95
            part.anchorPoint = CGPoint(x: 0.95 / length, y: 0.5)
            part.position = rear
            part.setAffineTransform(CGAffineTransform(rotationAngle: angle))
            layer.addSublayer(part)
        }
        layer.addSublayer(closedWords)
        layer.addSublayer(openWords)
        widths = (Self.write("DRS closed", on: closedWords, NSColor(white: 1, alpha: 0.86), scale: scale),
                  Self.write("DRS open", on: openWords, NSColor(srgbRed: 0.01, green: 0.13, blue: 0.06, alpha: 1), scale: scale))
    }

    func show(open: Double) {
        let open = min(max(open, 0), 1)
        guard open != shown else { return }
        shown = open
        let width = Self.indent + widths.closed + (widths.open - widths.closed) * open + 7
        for part in [plate, light] { part.bounds = CGRect(x: 0, y: 0, width: width, height: Self.height) }
        haze.position = CGPoint(x: width / 2, y: Self.height / 2)
        plate.opacity = Float(1 - open)
        light.opacity = Float(open)
        haze.opacity = Float(open)
        closedWords.opacity = Float(max(1 - open * 2, 0))
        openWords.opacity = Float(max(open * 2 - 1, 0))
        flap.setAffineTransform(CGAffineTransform(rotationAngle: 0.98 - 0.94 * open))
        for part in [flap, plane] {
            part.backgroundColor = CGColor(srgbRed: 0.9 - 0.89 * open, green: 0.9 - 0.77 * open, blue: 0.9 - 0.84 * open, alpha: 1)
        }
    }

    private static func write(_ text: String, on layer: CALayer, _ color: NSColor, scale: CGFloat) -> CGFloat {
        guard let image = HeroArt.text(text, font: font, color: color, scale: scale) else { return 0 }
        layer.contents = image
        let size = CGSize(width: CGFloat(image.width) / scale, height: CGFloat(image.height) / scale)
        layer.frame = CGRect(origin: CGPoint(x: indent - 1, y: (12.3 - font.ascender).rounded()), size: size)
        return size.width - 2
    }
}

/// A number whose digits are pictures, set to the right
@MainActor
private final class Digits {
    let layer = CALayer()
    private let images: [CGImage?]
    private var places: [CALayer] = []
    private var shown: [Int?]

    init(_ images: [CGImage?], count: Int, scale: CGFloat) {
        self.images = images
        shown = Array(repeating: nil, count: count)
        // All digits are as wide as the widest one, so that nothing moves while they change.
        let width = CGFloat(images.compactMap { $0?.width }.max() ?? 0) / scale - 1, height = CGFloat(images.first??.height ?? 0) / scale
        for place in 0..<count {
            let digit = CALayer()
            digit.contentsGravity = .center
            digit.contentsScale = scale
            digit.frame = CGRect(x: -width * CGFloat(place + 1), y: 0, width: width, height: height).integral
            layer.addSublayer(digit)
            places.append(digit)
        }
    }

    func show(_ number: Int) {
        var rest = max(number, 0)
        for (place, digit) in places.enumerated() {
            let value = place == 0 || rest > 0 ? rest % 10 : nil
            rest /= 10
            guard shown[place] != value else { continue }
            shown[place] = value
            digit.contents = value.flatMap { images[$0] }
        }
    }
}
