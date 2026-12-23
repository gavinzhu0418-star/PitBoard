import AppKit
import SwiftUI

/// Large digits that roll over when they change. Core Animation does the rolling on its own, so that a countdown costs
/// next to nothing although it changes every second.
struct RollingNumber: NSViewRepresentable {
    let text: String

    func makeNSView(context: Context) -> RollingNumberView { RollingNumberView() }

    func updateNSView(_ view: RollingNumberView, context: Context) { view.show(text) }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: RollingNumberView, context: Context) -> CGSize? {
        RollingNumberView.size(of: text)
    }
}

final class RollingNumberView: NSView {
    private struct Cell {
        var shown = CALayer()
        var spare = CALayer()
    }

    private var cells: [Cell] = []
    private var text = ""

    static let height: CGFloat = 30
    /// Digits are drawn a little larger than their place, so that the shadow isn't cut off.
    private static let bleed: CGFloat = 6
    private static let tracking: CGFloat = -0.3

    private static let font: NSFont = {
        let font = NSFont.systemFont(ofSize: 25, weight: .semibold, width: .expanded)
        let digits: [NSFontDescriptor.FeatureKey: Int] = [.typeIdentifier: kNumberSpacingType, .selectorIdentifier: kMonospacedNumbersSelector]
        return NSFont(descriptor: font.fontDescriptor.addingAttributes([.featureSettings: [digits]]), size: 25) ?? font
    }()
    private static let digitWidth = ("0" as NSString).size(withAttributes: [.font: font]).width + tracking
    private static var pictures: [Character: CGImage] = [:]

    static func size(of text: String) -> CGSize {
        CGSize(width: (digitWidth * CGFloat(text.count)).rounded(.up), height: height)
    }

    init() {
        super.init(frame: .zero)
        wantsLayer = true
    }

    required init?(coder: NSCoder) { nil }

    override var isFlipped: Bool { true }

    func show(_ text: String) {
        guard text != self.text else { return }
        let old = self.text
        self.text = text
        withoutImplicitAnimations {
            if text.count != old.count { rebuild(count: text.count) }
            let isRolling = text.count == old.count && window != nil && !Motion.isReduced
            // A smaller number comes from above, a larger one from below. After 00 a countdown goes on the same way.
            let before = Int(old) ?? 0
            let direction: CGFloat = before == 0 || (Int(text) ?? 0) < before ? -1 : 1
            let last = text.count == old.count ? Array(old) : []
            for (index, digit) in text.enumerated() where last.isEmpty || digit != last[index] {
                change(index, to: digit, direction: isRolling ? direction : nil)
            }
        }
    }

    private func rebuild(count: Int) {
        for cell in cells {
            cell.shown.removeFromSuperlayer()
            cell.spare.removeFromSuperlayer()
        }
        cells = (0..<count).map { index in
            let cell = Cell()
            for digit in [cell.shown, cell.spare] {
                digit.frame = CGRect(x: CGFloat(index) * Self.digitWidth - Self.bleed, y: -Self.bleed,
                                     width: Self.digitWidth + Self.bleed * 2, height: Self.height + Self.bleed * 2)
                digit.opacity = 0
                layer?.addSublayer(digit)
            }
            return cell
        }
    }

    private func change(_ index: Int, to digit: Character, direction: CGFloat?) {
        let old = cells[index].shown, new = cells[index].spare
        cells[index] = Cell(shown: new, spare: old)
        new.contents = Self.picture(of: digit)
        new.opacity = 1
        old.opacity = 0
        old.removeAllAnimations()
        new.removeAllAnimations()
        guard let direction else { return }
        let down: CGFloat = layer?.contentsAreFlipped() == true ? 1 : -1
        let travel = 12 * direction * down
        roll(new, from: travel, to: 0)
        fade(new, from: 0, to: 1, in: 0.32)
        roll(old, from: 0, to: -travel)
        // It is gone before it gets to the unit underneath.
        fade(old, from: 1, to: 0, in: 0.16)
    }

    private func roll(_ digit: CALayer, from: CGFloat, to: CGFloat) {
        let animation = CASpringAnimation(perceptualDuration: 0.32, bounce: 0)
        animation.keyPath = "transform.translation.y"
        animation.fromValue = from
        animation.toValue = to
        animation.duration = animation.settlingDuration
        digit.add(animation, forKey: "roll")
    }

    private func fade(_ digit: CALayer, from: Float, to: Float, in time: TimeInterval) {
        let animation = CABasicAnimation(keyPath: "opacity")
        animation.fromValue = from
        animation.toValue = to
        animation.duration = time
        animation.timingFunction = CAMediaTimingFunction(name: .easeOut)
        digit.add(animation, forKey: "fade")
    }

    private static func picture(of digit: Character) -> CGImage? {
        if let known = pictures[digit] { return known }
        let size = CGSize(width: digitWidth + bleed * 2, height: height + bleed * 2)
        let scale: CGFloat = 2
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: Int((size.width * scale).rounded(.up)), height: Int(size.height * scale), bitsPerComponent: 8,
                                      bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.scaleBy(x: scale, y: scale)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        context.setShadow(offset: CGSize(width: 0, height: -1 * scale), blur: 3 * scale, color: CGColor(gray: 0, alpha: 0.2))
        let text = NSAttributedString(string: String(digit), attributes: [.font: font, .foregroundColor: NSColor.white])
        text.draw(at: CGPoint(x: bleed + (digitWidth - tracking - text.size().width) / 2, y: bleed + (height - text.size().height) / 2))
        NSGraphicsContext.restoreGraphicsState()
        let picture = context.makeImage()
        pictures[digit] = picture
        return picture
    }
}
