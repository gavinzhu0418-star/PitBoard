import Foundation

struct Cache: Codable {
    let fetchedAt: Date
    let seasons: [Season]
    var standings: Standings? = nil
    var board: SessionBoard? = nil
    var extras: [String: RaceExtras]? = nil           // "season-round" → tyres, circuit facts, last race here
    var winners: [String: Winner]? = nil              // "season-round" → who won
    var paints: [Int: [String: String]]? = nil        // year → driver code → team colour (hex), from OpenF1
}

/// Everything that was downloaded, in ~/Library/Caches/PitBoard
enum Store {
    static let folder: URL = {
        let dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("PitBoard", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()

    private static let file = folder.appendingPathComponent("schedule.json")

    static func load() -> Cache? {
        guard let data = try? Data(contentsOf: file) else { return nil }
        return try? JSONDecoder().decode(Cache.self, from: data)
    }

    static func save(_ cache: Cache) {
        try? JSONEncoder().encode(cache).write(to: file, options: .atomic)
    }

    // MARK: Pole laps, one file per circuit

    private static func lapFile(_ circuitId: String) -> URL {
        let laps = folder.appendingPathComponent("laps", isDirectory: true)
        try? FileManager.default.createDirectory(at: laps, withIntermediateDirectories: true)
        return laps.appendingPathComponent("\(circuitId).json")
    }

    static func poleLap(_ circuitId: String) -> PoleLap? {
        guard let data = try? Data(contentsOf: lapFile(circuitId)),
              let lap = try? JSONDecoder().decode(PoleLap.self, from: data),
              lap.trace.time.count == TrackLine.count, lap.trace.speed.count == TrackLine.count else { return nil }
        return lap
    }

    static func save(_ lap: PoleLap) {
        try? JSONEncoder().encode(lap).write(to: lapFile(lap.circuitId), options: .atomic)
    }
}
