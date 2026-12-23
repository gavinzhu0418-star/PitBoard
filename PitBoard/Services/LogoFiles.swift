import AppKit

/// A logo without the empty edge of its file
struct LogoPicture {
    let image: CGImage
    /// From the middle of the picture to the middle of its weight, as parts of its width and height. A logo that is
    /// heavier on one side looks as if it were in the wrong place, although it is in the middle.
    let offset: CGSize
    /// How light it is where it isn't transparent, 0...1
    let lightness: Double
}

/// The teams' logos that have been loaded so far
struct LogoShelf: Equatable {
    var logos: [TeamLogo: [TeamLogo.Look: LogoPicture]] = [:]

    static func == (a: LogoShelf, b: LogoShelf) -> Bool { a.logos.keys == b.logos.keys }

    /// In its own colours, unless they are too dark to stand out in dark mode: then it is white.
    func picture(of logo: TeamLogo, isDark: Bool) -> LogoPicture? {
        guard let looks = logos[logo] else { return nil }
        guard let color = looks[.color] else { return looks[.white] }
        return isDark && color.lightness < 0.42 ? looks[.white] ?? color : color
    }
}

/// The logos come from formula1.com and stay in the cache. They belong to the teams and to Formula 1, so none of them comes
/// with PitBoard.
enum LogoFiles {
    private static let folder: URL = {
        let folder = Store.folder.appendingPathComponent("logos", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }()

    /// Both looks, or nothing if one of them is missing
    static func cached(_ logo: TeamLogo) -> [TeamLogo.Look: LogoPicture]? {
        var looks: [TeamLogo.Look: LogoPicture] = [:]
        for look in TeamLogo.Look.allCases {
            guard let data = try? Data(contentsOf: file(logo, look)), let picture = picture(data) else { return nil }
            looks[look] = picture
        }
        return looks
    }

    private static func file(_ logo: TeamLogo, _ look: TeamLogo.Look) -> URL {
        folder.appendingPathComponent(logo.fileName(look) + ".webp")
    }

    /// nil when formula1.com doesn't have this team's logo either
    static func load(_ logo: TeamLogo) async throws -> [TeamLogo.Look: LogoPicture]? {
        for candidate in [logo, logo.yearBefore] {
            if let known = cached(candidate) { return known }
            var looks: [TeamLogo.Look: LogoPicture] = [:]
            for look in TeamLogo.Look.allCases {
                guard let address = candidate.address(look) else { continue }
                do {
                    let data = try await API.data(address)
                    guard let picture = picture(data) else { continue }
                    try? data.write(to: file(candidate, look), options: .atomic)
                    looks[look] = picture
                } catch let error as HTTPStatusError where error.code == 404 {
                    continue
                }
            }
            if !looks.isEmpty { return looks }
        }
        return nil
    }

    // MARK: Formula 1's own

    private static let seriesFile = folder.appendingPathComponent("f1.png")
    /// The one that formula1.com gives as its logo
    private static let seriesAddress = URL(string: "https://www.formula1.com/etc/designs/fom-website/images/f1-logo-red.png")

    static func cachedSeries() -> CGImage? { (try? Data(contentsOf: seriesFile)).flatMap(picture)?.image }

    static func loadSeries() async throws -> CGImage? {
        guard let seriesAddress else { return nil }
        let data = try await API.data(seriesAddress)
        guard let picture = picture(data) else { return nil }
        try? data.write(to: seriesFile, options: .atomic)
        return picture.image
    }

    // MARK: -

    static func picture(_ data: Data) -> LogoPicture? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
              let logo = Art.canvas(image.width, image.height, { $0.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height)) }),
              let bytes = logo.dataProvider?.data as Data? else { return nil }
        var left = logo.width, right = -1, top = logo.height, bottom = -1
        var weight = 0.0, across = 0.0, down = 0.0, light = 0.0
        for y in 0..<logo.height {
            for x in 0..<logo.width {
                let at = y * logo.bytesPerRow + x * 4   // blue, green, red, alpha; the colours are already multiplied by it
                let alpha = Double(bytes[at + 3])
                guard alpha > 24 else { continue }
                left = min(left, x)
                right = max(right, x)
                top = min(top, y)
                bottom = max(bottom, y)
                weight += alpha
                across += alpha * (Double(x) + 0.5)
                down += alpha * (Double(y) + 0.5)
                light += 0.114 * Double(bytes[at]) + 0.587 * Double(bytes[at + 1]) + 0.299 * Double(bytes[at + 2])
            }
        }
        guard left <= right, top <= bottom, weight > 0 else { return nil }
        let frame = CGRect(x: left, y: top, width: right - left + 1, height: bottom - top + 1)
        guard let picture = logo.cropping(to: frame) else { return nil }
        return LogoPicture(image: picture, offset: CGSize(width: (across / weight - frame.midX) / frame.width, height: (down / weight - frame.midY) / frame.height),
                           lightness: light / weight)
    }
}
