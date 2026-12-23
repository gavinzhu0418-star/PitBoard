import AppKit

/// The official map of a circuit
struct CircuitMap {
    let image: NSImage
    /// Drawn in light lines, for a dark background
    let isLight: Bool

    init(_ image: NSImage) {
        self.image = image
        isLight = wantsDarkBackground(image)
    }
}

/// Where it comes from: the "detailed" one on each formula1.com race page
enum TrackMap {
    /// Candidate slugs for the race page https://www.formula1.com/en/racing/<year>/<slug>, tried in order.
    /// Mostly the country name; a few exceptions are listed; the race name comes last
    /// (e.g. the 2026 Bahrain GP held in Malaysia still lives at "bahrain")
    static func pageSlugs(_ race: Race) -> [String] {
        let special = [
            "americas": "united-states", "miami": "miami", "vegas": "las-vegas",
            "silverstone": "great-britain", "yas_marina": "united-arab-emirates",
            "catalunya": "barcelona-catalunya", "imola": "emilia-romagna",
        ]
        var slugs: [String] = []
        if let id = race.circuit.circuitId, let s = special[id] { slugs.append(s) }
        if let country = race.circuit.location?.country { slugs.append(urlSlug(country)) }
        if let r = race.raceName.range(of: " Grand Prix") {
            slugs.append(urlSlug(String(race.raceName[..<r.lowerBound])))
        }
        var seen = Set<String>()
        return slugs.filter { seen.insert($0).inserted }
    }

    static func racePage(_ race: Race, slug: String) -> URL? {
        URL(string: "https://www.formula1.com/en/racing/\(race.season)/\(slug)")
    }

    static func imageURL(for race: Race) async throws -> URL {
        var failure: Error = AppError(message: "no map on the F1 race page")
        for slug in pageSlugs(race) {
            guard let page = racePage(race, slug: slug) else { continue }
            do {
                if let url = try await findImage(on: page) { return url }
            } catch {
                failure = error
            }
        }
        throw failure
    }

    /// Find …/track/<year>track<circuit>detailed.webp in the race page's HTML
    static func findImage(on page: URL) async throws -> URL? {
        let html = try await Pages.text(page).replacingOccurrences(of: "\\/", with: "/")
        let pattern = #"https://media\.formula1\.com/image/upload/[^"'\s<>]*?/track/[^"'\s<>]*?detailed\.(webp|png|jpg)"#
        guard let range = html.range(of: pattern, options: .regularExpression) else { return nil }
        return URL(string: String(html[range]))
    }

    static let folder: URL = {
        let dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("PitBoard/maps", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()

    /// Use the local cache first; download from formula1.com only when it's missing
    static func load(_ race: Race) async throws -> CircuitMap {
        let file = folder.appendingPathComponent(race.key)
        if let data = try? Data(contentsOf: file), let image = NSImage(data: data) { return CircuitMap(image) }
        let data = try await API.data(try await imageURL(for: race))
        guard let image = NSImage(data: data) else { throw AppError(message: "unreadable image") }
        try? data.write(to: file)
        return CircuitMap(image)
    }
}

/// A mostly light map (e.g. white lines) gets a dark card, anything else a white one, so it stays readable
func wantsDarkBackground(_ image: NSImage) -> Bool {
    guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return false }
    let side = 48
    var pixels = [UInt8](repeating: 0, count: side * side * 4)
    pixels.withUnsafeMutableBytes { buffer in
        guard let ctx = CGContext(data: buffer.baseAddress, width: side, height: side, bitsPerComponent: 8,
                                  bytesPerRow: side * 4, space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: side, height: side))
    }
    var sum = 0.0, weight = 0.0
    for i in stride(from: 0, to: pixels.count, by: 4) {
        let alpha = Double(pixels[i + 3]) / 255
        guard alpha > 0.05 else { continue }
        // Pixels are premultiplied, so their sum divided by the total alpha is the alpha-weighted mean brightness
        sum += (0.299 * Double(pixels[i]) + 0.587 * Double(pixels[i + 1]) + 0.114 * Double(pixels[i + 2])) / 255
        weight += alpha
    }
    return weight > 0 && sum / weight > 0.6
}
