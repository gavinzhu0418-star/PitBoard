import Foundation

// What the cards show, worked out from what was downloaded.

/// A line of the standings
struct StandingRow: Identifiable, Equatable {
    let id: String
    let position: String
    let name: String
    /// Drivers: the team. Teams: who drives for it.
    let detail: String
    let paint: Paint
    let logo: TeamLogo?
    let points: Double
    let pointsText: String
    /// One of the first three, and nobody can take that place any more
    let isDecided: Bool
}

struct StandingsTable: Equatable {
    var title = ""
    var drivers: [StandingRow] = []
    var teams: [StandingRow] = []
}

/// A team's colour is the colour of one of its drivers; OpenF1 only has colours for drivers.
func teamPaints(_ standings: Standings?, driverPaints: [String: String]) -> [String: Paint] {
    var paints: [String: Paint] = [:]
    let drivers = standings?.drivers ?? []
    // Whoever drove for one team only comes first: with him there is no doubt.
    for entry in drivers.filter({ $0.constructors.count == 1 }) + drivers.filter({ $0.constructors.count > 1 }) {
        guard let team = entry.constructors.last?.constructorId, paints[team] == nil,
              let code = entry.driver.code, let paint = Paint(hex: driverPaints[code]) else { continue }
        paints[team] = paint
    }
    return paints
}

/// The team a driver is with now. The list of his teams isn't in the order he drove for them, so his colour decides.
func currentTeam(_ entry: DriverStanding, paints: [String: Paint], driverPaints: [String: String]) -> StandingConstructor? {
    let paint = entry.driver.code.flatMap { Paint(hex: driverPaints[$0]) }
    return entry.constructors.first { paint != nil && paints[$0.constructorId] == paint } ?? entry.constructors.last
}

func makeStandings(_ standings: Standings, seasons: [Season], driverPaints: [String: String],
                   now: Date = Date()) -> StandingsTable {
    let races = seasons.first { $0.year == standings.season }?.races ?? []
    let available = pointsStillAvailable(races: races, standingsRound: standings.round, now: now)
    let paints = teamPaints(standings, driverPaints: driverPaints)

    // Without the calendar of that season nobody knows how many points are left. A season before the current one is over.
    let isOver = races.isEmpty ? seasons.contains { $0.year > standings.season } : available.driver == 0
    func locked(_ points: [Double], _ available: Double) -> Set<Int> {
        races.isEmpty && !isOver ? [] : lockedPositions(points, available: available)
    }

    var table = StandingsTable(title: isOver ? "\(standings.season) final" : "\(standings.season)")
    let driversLocked = locked(standings.drivers.map { Double($0.points) ?? 0 }, available.driver)
    table.drivers = standings.drivers.enumerated().map { index, entry in
        let team = currentTeam(entry, paints: paints, driverPaints: driverPaints)
        return StandingRow(
            id: entry.driver.driverId, position: entry.position ?? "–", name: entry.driver.familyName,
            detail: team.map(teamName) ?? "",
            paint: Paint(hex: entry.driver.code.flatMap { driverPaints[$0] })
                ?? team.flatMap { paints[$0.constructorId] } ?? .neutral,
            logo: team.map { TeamLogo(constructorId: $0.constructorId, year: standings.season) },
            points: Double(entry.points) ?? 0, pointsText: entry.points,
            isDecided: index < 3 && driversLocked.contains(index + 1))
    }
    // Among the teams only the title counts
    let teamsLocked = locked(standings.teams.map { Double($0.points) ?? 0 }, available.team)
    table.teams = standings.teams.enumerated().map { index, entry in
        let id = entry.constructor.constructorId
        let drivers = standings.drivers.filter {
            currentTeam($0, paints: paints, driverPaints: driverPaints)?.constructorId == id
        }
        return StandingRow(
            id: id, position: entry.position ?? "–", name: teamName(entry.constructor),
            detail: drivers.map(\.driver.familyName).joined(separator: " · "),
            paint: paints[id] ?? .neutral, logo: TeamLogo(constructorId: id, year: standings.season),
            points: Double(entry.points) ?? 0, pointsText: entry.points,
            isDecided: index == 0 && teamsLocked.contains(1))
    }
    return table
}

// MARK: - Latest session

/// A line of the latest session's result
struct ResultRow: Identifiable, Equatable {
    let id: String
    /// "4", or "–" for whoever wasn't classified
    let position: String
    let code: String
    let name: String
    let paint: Paint
    let logo: TeamLogo?
    let time: String
    let isFastest: Bool
}

struct ResultTable: Equatable {
    var title = ""
    var rows: [ResultRow] = []
    /// Sprint and race: who set the fastest lap
    var fastestLap: ResultRow?

    /// The first three, for the podium. Whoever wasn't classified doesn't get on it.
    var podium: [ResultRow] { Array(rows.prefix(3).filter { $0.position != "–" }) }
    var others: [ResultRow] { Array(rows.dropFirst(podium.count)) }

    /// How far each of the first three had come when the first one was at the finish line, 0.5...1. Half of the way stands
    /// for the largest gap, but at least for three seconds in a race and for three tenths of a second on a lap.
    var sprint: [Double] {
        let times = podium.map { seconds($0.time) }
        let isRace = podium.contains { $0.time.hasPrefix("+") }
        let gaps = zip(podium, times).map { row, time -> Double in
            guard let time, let best = times.first ?? nil else { return .infinity }
            return row.time.hasPrefix("+") ? time : time - best
        }
        let most = max(gaps.filter(\.isFinite).max() ?? 0, isRace ? 3 : 0.3)
        return gaps.enumerated().map { index, gap in index == 0 ? 1 : 1 - 0.5 * min(max(gap, 0) / most, 1) }
    }
}

/// "1:27:36.635", "1:29.841" and "+1.672s" in seconds; nil for "+1 Lap", "DNF" and "—"
func seconds(_ text: String) -> Double? {
    let parts = text.trimmingCharacters(in: CharacterSet(charactersIn: "+s")).split(separator: ":").map { Double($0) }
    guard !parts.isEmpty else { return nil }
    return parts.reduce(0) { sum, part in sum.flatMap { sum in part.map { sum * 60 + $0 } } }
}

/// - Parameter names: driver code → family name; OpenF1 writes "Perez", Jolpica "Pérez"
func makeResult(_ board: SessionBoard, seasons: [Season], names: [String: String]) -> ResultTable {
    func row(_ row: BoardRow, position: String, id: String) -> ResultRow {
        ResultRow(id: id, position: position, code: row.code, name: names[row.code] ?? row.name ?? row.code,
                  paint: Paint(hex: row.colour) ?? .neutral, logo: TeamLogo(teamName: row.team, year: board.year),
                  time: row.time, isFastest: row.fastest ?? false)
    }
    // "Abu Dhabi · Race" reads better than the place OpenF1 has ("Yas Island · Race")
    var title = board.title
    if let session = board.session, let info = Circuits.withOpenF1Key(board.circuitKey),
       let race = seasons.first(where: { $0.year == board.year })?.races.first(where: { $0.circuit.circuitId == info.id }) {
        title = "\(race.titleParts.name) · \(session)"
    }
    return ResultTable(
        title: title,
        rows: board.rows.map { row($0, position: $0.position > 0 ? "\($0.position)" : "–", id: $0.code) },
        fastestLap: board.fastestLap.map { row($0, position: "FL", id: "fastest") })
}

// MARK: - Tyres and circuit

/// One of the top three in the last race here
struct StrategyLine: Identifiable, Equatable {
    let position: Int
    let code: String
    let paint: Paint
    let stints: [StintSpan]
    var id: Int { position }
    var pits: String { pitText(pitLaps(stints)) }
}

struct StrategyTable: Equatable {
    var title = "Last race here"
    /// Whether anybody has looked for it yet
    var isKnown = false
    var laps = 0
    var lines: [StrategyLine] = []
    /// [1, 2, 3]: C1 is this weekend's hard, C2 the medium, C3 the soft tyre
    var compounds: [Int] = []
    var lapLimit: Int?

    var isEmpty: Bool { lines.isEmpty && compounds.isEmpty && lapLimit == nil }
}

func makeStrategy(_ extras: RaceExtras?) -> StrategyTable {
    var table = StrategyTable()
    table.isKnown = extras?.pastSeason != nil
    table.compounds = extras?.compounds ?? []
    table.lapLimit = extras?.lapLimit
    if let past = extras?.past {
        table.title = "\(past.place) \(past.year) · Top 3"
        table.laps = past.laps
        table.lines = past.rows.map {
            StrategyLine(position: $0.position, code: $0.code, paint: Paint(hex: $0.colour) ?? .neutral, stints: $0.stints)
        }
    }
    return table
}

struct LapRecord: Equatable {
    let time: String
    /// "VER"
    let holder: String?
    /// The colour of the team he set it with
    let paint: Paint?
    let year: Int?
}

struct CircuitTable: Equatable {
    var name = ""
    var place = ""
    var length: String?
    var laps: Int?
    var record: LapRecord?
}

func makeCircuit(_ race: Race, extras: RaceExtras?, teamPaints: [String: Paint]) -> CircuitTable {
    let location = race.circuit.location
    var table = CircuitTable(name: race.circuit.circuitName,
                             place: [location?.locality, location?.country].compactMap { $0 }.joined(separator: ", "))
    guard let facts = extras?.facts else { return table }
    table.length = facts.length?.replacingOccurrences(of: " km", with: "")
    table.laps = facts.laps
    if let time = facts.recordTime {
        table.record = LapRecord(
            time: time, holder: extras?.record?.code ?? facts.recordName.map(fallbackCode),
            paint: extras?.record.flatMap { teamPaints[teamLineage($0.constructorId)] }, year: facts.recordYear)
    }
    return table
}
