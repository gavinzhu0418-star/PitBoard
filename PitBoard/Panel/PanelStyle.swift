import SwiftUI

/// Sizes and times of the panel
enum PanelStyle {
    static let width: CGFloat = 680
    static let padding: CGFloat = 10
    static let gap: CGFloat = 10
    static let cornerRadius: CGFloat = 24
    /// Whatever sits in a corner of the panel is round around the same centre
    static let innerRadius: CGFloat = cornerRadius - padding
    static let heroSize = CGSize(width: width - padding * 2, height: 360)
    static let stageSize = CGSize(width: width - padding * 2, height: 318)
    static let footerHeight: CGFloat = 34
    static let height = padding + heroSize.height + gap + stageSize.height + footerHeight
    /// Around the panel, for the fine line the system draws along the outside of its glass
    static let rim: CGFloat = 1

    /// Between the menu bar and the panel, like the panels macOS opens itself
    static let menuBarGap: CGFloat = 1
    static let screenMargin: CGFloat = 8

    static let openingTime: TimeInterval = 0.16
    static let openingSlide: CGFloat = 8
    static let closingTime: TimeInterval = 0.12
}

extension Animation {
    init(_ spring: Spring) {
        self = .spring(response: spring.response, dampingFraction: spring.damping)
    }
}

/// The colour of text on the panel. Anything can be behind the glass, a white page as well as a dark picture, so even the
/// faintest text stays closer to white (or black) than on a plain window.
struct Ink: ShapeStyle {
    enum Level { case strong, soft, faint }

    let level: Level

    func resolve(in environment: EnvironmentValues) -> Color {
        let isDark = environment.colorScheme == .dark
        let opacity = switch level {
        case .strong: isDark ? 0.96 : 0.88
        case .soft: isDark ? 0.78 : 0.68
        case .faint: isDark ? 0.62 : 0.54
        }
        let more = environment.colorSchemeContrast == .increased ? (1 - opacity) * 0.6 : 0
        return (isDark ? Color.white : .black).opacity(opacity + more)
    }
}

extension ShapeStyle where Self == Ink {
    static var strong: Ink { Ink(level: .strong) }
    static var soft: Ink { Ink(level: .soft) }
    static var faint: Ink { Ink(level: .faint) }
}
