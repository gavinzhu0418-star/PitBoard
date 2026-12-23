import Foundation

/// How high the sun stands above the horizon, in degrees (negative at night). Good to about a quarter of a degree.
func sunAltitude(latitude: Double, longitude: Double, at date: Date) -> Double {
    let days = date.timeIntervalSince1970 / 86400 - 10957.5   // since noon on 1 January 2000
    let anomaly = (357.529 + 0.98560028 * days) * .pi / 180
    let meanLongitude = 280.459 + 0.98564736 * days
    let ecliptic = (meanLongitude + 1.915 * sin(anomaly) + 0.02 * sin(2 * anomaly)) * .pi / 180
    let tilt = 23.439 * Double.pi / 180
    let declination = asin(sin(tilt) * sin(ecliptic))
    let ascension = atan2(cos(tilt) * sin(ecliptic), cos(ecliptic))
    let siderealHours = (18.697374558 + 24.06570982441908 * days).truncatingRemainder(dividingBy: 24)
    let hourAngle = (siderealHours * 15 + longitude) * .pi / 180 - ascension
    let phi = latitude * .pi / 180
    return asin(sin(phi) * sin(declination) + cos(phi) * cos(declination) * cos(hourAngle)) * 180 / .pi
}

/// The colours of the sky above a circuit, from the top down to the horizon
struct Sky: Equatable {
    /// Red, green, blue (0...1)
    typealias Tone = SIMD3<Double>

    let top: Tone
    let middle: Tone
    let horizon: Tone
    /// 0 by day, 1 once the stars are out
    let night: Double

    /// Sun altitude → colours. White text stays readable on the upper two thirds of every one of them.
    private static let palette: [(altitude: Double, tones: [Tone])] = [
        (-90, [tone(0x04060F), tone(0x0A1026), tone(0x141C3A)]),
        (-18, [tone(0x050816), tone(0x0C1330), tone(0x1A2348)]),
        (-9, [tone(0x0A1034), tone(0x221F55), tone(0x5B3560)]),
        (-3, [tone(0x141B4B), tone(0x4B2F6B), tone(0xB9516A)]),
        (2, [tone(0x1C2C6B), tone(0x66488A), tone(0xE3835B)]),
        (8, [tone(0x1B4587), tone(0x4674B0), tone(0xC99A80)]),
        (18, [tone(0x114A93), tone(0x2B72B8), tone(0x6FA5D0)]),
        (90, [tone(0x0C4490), tone(0x226CB8), tone(0x5897CC)]),
    ]

    init(sunAltitude altitude: Double) {
        let i = max(0, min(Self.palette.count - 2, (Self.palette.firstIndex { $0.altitude > altitude } ?? 1) - 1))
        let low = Self.palette[i], high = Self.palette[i + 1]
        let part = min(max((altitude - low.altitude) / (high.altitude - low.altitude), 0), 1)
        let tones = zip(low.tones, high.tones).map { $0 + ($1 - $0) * part }
        self.init(top: tones[0], middle: tones[1], horizon: tones[2], night: min(max((-altitude - 5) / 10, 0), 1))
    }

    private init(top: Tone, middle: Tone, horizon: Tone, night: Double) {
        self.top = top
        self.middle = middle
        self.horizon = horizon
        self.night = night
    }

    /// Without a known place: evening
    static let unknown = Sky(sunAltitude: -6)

    func mixed(with other: Sky, _ part: Double) -> Sky {
        Sky(top: top + (other.top - top) * part, middle: middle + (other.middle - middle) * part,
            horizon: horizon + (other.horizon - horizon) * part, night: night + (other.night - night) * part)
    }

    private static func tone(_ hex: Int) -> Tone {
        Tone(Double(hex >> 16 & 0xFF), Double(hex >> 8 & 0xFF), Double(hex & 0xFF)) / 255
    }
}
