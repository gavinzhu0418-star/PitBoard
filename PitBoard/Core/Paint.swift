import AppKit
import SwiftUI

/// A team's colour, the way OpenF1 writes it: "FF8000"
struct Paint: Hashable {
    let red: Double
    let green: Double
    let blue: Double

    init(_ hex: Int) {
        red = Double(hex >> 16 & 0xFF) / 255
        green = Double(hex >> 8 & 0xFF) / 255
        blue = Double(hex & 0xFF) / 255
    }

    init?(hex: String?) {
        guard let hex = hex?.replacingOccurrences(of: "#", with: ""), hex.count == 6,
              let value = Int(hex, radix: 16) else { return nil }
        self.init(value)
    }

    /// For whoever has no team
    static let neutral = Paint(0x8E8E93)

    var color: Color { Color(.sRGB, red: red, green: green, blue: blue) }
    var cgColor: CGColor { CGColor(srgbRed: red, green: green, blue: blue, alpha: 1) }
}

/// DRS is open: green on the display and beside the track, as a driver sees it. On the car, the flap itself shows it.
enum WingPaint {
    static let open = Paint(0x21F26B)
}

/// Blue for what the battery gives, gold for what it gets
enum EnergyPaint {
    static let deploy = Paint(0x42B0FF)
    static let recharge = Paint(0xFFC738)
}

extension Color {
    /// A colour that is different in light and dark mode
    init(light: Int, dark: Int) {
        self.init(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            let paint = Paint(isDark ? dark : light)
            return NSColor(srgbRed: paint.red, green: paint.green, blue: paint.blue, alpha: 1)
        })
    }

    /// The fastest lap
    static let fastest = Color(light: 0x7A2BB0, dark: 0xE2B4FF)
}

/// Pirelli's tyres, by OpenF1's names
enum Compound: String, CaseIterable {
    case soft = "SOFT", medium = "MEDIUM", hard = "HARD", intermediate = "INTERMEDIATE", wet = "WET"

    init?(_ name: String) { self.init(rawValue: name.uppercased()) }

    /// The ring on the side of the tyre. White wouldn't show up on a light panel.
    var color: Color {
        switch self {
        case .soft: Color(light: 0xE8352B, dark: 0xFF453A)
        case .medium: Color(light: 0xE0A800, dark: 0xFFD60A)
        case .hard: Color(light: 0x9AA0AB, dark: 0xF2F3F5)
        case .intermediate: Color(light: 0x2FA84F, dark: 0x32D158)
        case .wet: Color(light: 0x1E6FE0, dark: 0x3C96FF)
        }
    }

    /// The same ring on the picture of a tyre
    var paint: Paint {
        switch self {
        case .soft: Paint(0xE8202A)
        case .medium: Paint(0xFFD12E)
        case .hard: Paint(0xF0F0F0)
        case .intermediate: Paint(0x35B24A)
        case .wet: Paint(0x1E6FE0)
        }
    }

    var name: String { rawValue.prefix(1).uppercased() + rawValue.dropFirst().lowercased() }

    /// The three of a weekend, from the hardest to the softest
    static let weekend: [Compound] = [.hard, .medium, .soft]
}
