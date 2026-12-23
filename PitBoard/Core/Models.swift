import Foundation

// MARK: - Schedule (Jolpica, the Ergast successor)

struct Slot: Codable, Equatable {
    let date: String
    let time: String?
}

struct Location: Codable, Equatable {
    let locality: String?
    let country: String?
    let lat: String?    // for the weather forecast
    let long: String?
}

struct Circuit: Codable, Equatable {
    let circuitId: String?
    let circuitName: String
    let location: Location?

    enum CodingKeys: String, CodingKey {
        case circuitId, circuitName
        case location = "Location"
    }
}

struct Race: Codable, Equatable {
    let season: String
    let round: String
    let raceName: String
    let circuit: Circuit
    let date: String
    let time: String?
    let fp1, fp2, fp3, sprintQualifying, sprint, qualifying: Slot?

    enum CodingKeys: String, CodingKey {
        case season, round, raceName, date, time
        case circuit = "Circuit"
        case fp1 = "FirstPractice"
        case fp2 = "SecondPractice"
        case fp3 = "ThirdPractice"
        case sprintQualifying = "SprintQualifying"
        case sprint = "Sprint"
        case qualifying = "Qualifying"
    }
}

struct Season: Codable, Equatable {
    let year: Int
    let races: [Race]
}

/// The API wraps the races in a few layers: MRData → RaceTable → Races
struct ScheduleResponse: Decodable {
    let races: [Race]

    private enum RootKeys: String, CodingKey { case mrData = "MRData" }
    private enum MRKeys: String, CodingKey { case raceTable = "RaceTable" }
    private enum TableKeys: String, CodingKey { case races = "Races" }

    init(from decoder: Decoder) throws {
        let table = try decoder.container(keyedBy: RootKeys.self)
            .nestedContainer(keyedBy: MRKeys.self, forKey: .mrData)
            .nestedContainer(keyedBy: TableKeys.self, forKey: .raceTable)
        races = try table.decode([Race].self, forKey: .races)
    }
}

// MARK: - Standings and results (Jolpica)

struct StandingDriver: Codable, Equatable {
    let driverId: String
    let code: String?
    let familyName: String
}

struct StandingConstructor: Codable, Equatable {
    let constructorId: String
    let name: String
}

struct DriverStanding: Codable, Equatable {
    let position: String?
    let points: String
    let driver: StandingDriver
    let constructors: [StandingConstructor]

    enum CodingKeys: String, CodingKey {
        case position, points
        case driver = "Driver"
        case constructors = "Constructors"
    }
}

struct TeamStanding: Codable, Equatable {
    let position: String?
    let points: String
    let constructor: StandingConstructor

    enum CodingKeys: String, CodingKey {
        case position, points
        case constructor = "Constructor"
    }
}

/// MRData → StandingsTable → StandingsLists[0] → DriverStandings or ConstructorStandings
struct StandingsResponse<Item: Codable>: Decodable {
    let round: Int
    let items: [Item]

    private enum Keys: String, CodingKey {
        case mrData = "MRData", table = "StandingsTable", lists = "StandingsLists", round
        case drivers = "DriverStandings", teams = "ConstructorStandings"
    }

    init(from decoder: Decoder) throws {
        var lists = try decoder.container(keyedBy: Keys.self)
            .nestedContainer(keyedBy: Keys.self, forKey: .mrData)
            .nestedContainer(keyedBy: Keys.self, forKey: .table)
            .nestedUnkeyedContainer(forKey: .lists)
        guard !lists.isAtEnd else {
            round = 0
            items = []
            return
        }
        let first = try lists.nestedContainer(keyedBy: Keys.self)
        round = Int(try first.decodeIfPresent(String.self, forKey: .round) ?? "") ?? 0
        items = try first.decodeIfPresent([Item].self, forKey: .drivers)
            ?? first.decodeIfPresent([Item].self, forKey: .teams) ?? []
    }
}

struct Standings: Codable, Equatable {
    let season: Int
    let round: Int
    let drivers: [DriverStanding]
    let teams: [TeamStanding]
}

/// One race result with its fastest lap (Jolpica /results)
struct RaceResult: Codable {
    let driver: StandingDriver
    let constructor: StandingConstructor
    let fastestLap: FastestLap?

    struct FastestLap: Codable {
        let rank: String?
        let time: LapTime?

        struct LapTime: Codable {
            let time: String?
        }

        enum CodingKeys: String, CodingKey {
            case rank
            case time = "Time"
        }
    }

    enum CodingKeys: String, CodingKey {
        case driver = "Driver"
        case constructor = "Constructor"
        case fastestLap = "FastestLap"
    }
}

/// MRData → RaceTable → Races[] → Results[], with the round each result belongs to
struct ResultsResponse: Decodable {
    let races: [(round: String, results: [RaceResult])]

    /// All races flattened
    var results: [RaceResult] { races.flatMap(\.results) }

    private enum Keys: String, CodingKey {
        case mrData = "MRData", table = "RaceTable", races = "Races", results = "Results", round
    }

    init(from decoder: Decoder) throws {
        var list = try decoder.container(keyedBy: Keys.self)
            .nestedContainer(keyedBy: Keys.self, forKey: .mrData)
            .nestedContainer(keyedBy: Keys.self, forKey: .table)
            .nestedUnkeyedContainer(forKey: .races)
        var all: [(round: String, results: [RaceResult])] = []
        while !list.isAtEnd {
            let race = try list.nestedContainer(keyedBy: Keys.self)
            all.append((round: try race.decodeIfPresent(String.self, forKey: .round) ?? "",
                        results: try race.decodeIfPresent([RaceResult].self, forKey: .results) ?? []))
        }
        races = all
    }
}

/// Who won a Grand Prix
struct Winner: Codable, Equatable {
    let code: String
    let name: String
    let constructorId: String
    let team: String
}

// MARK: - OpenF1 (decoded with convertFromSnakeCase)

struct OFMeeting: Codable {
    let meetingKey: Int
    let meetingName: String
    let location: String?
    let countryName: String?
    let circuitKey: Int?
    let circuitShortName: String?
    let dateStart: String?
    let isCancelled: Bool?
}

struct OFSession: Codable {
    let sessionKey: Int
    let sessionName: String
    let dateStart: String?
    let dateEnd: String?
    let meetingKey: Int?
    let circuitKey: Int?
    let location: String?
    let countryName: String?
    let circuitShortName: String?
    let year: Int?
    let isCancelled: Bool?
}

struct OFDriver: Codable {
    let driverNumber: Int
    let nameAcronym: String?
    let lastName: String?
    let teamName: String?
    let teamColour: String?
}

struct OFResult: Codable {
    let position: Int?
    let driverNumber: Int
    let duration: LapValue?        // best lap (practice, qualifying) or total time (sprint, race)
    let gapToLeader: GapValue?
    let dnf: Bool?
    let dns: Bool?
    let dsq: Bool?
}

/// gap_to_leader: seconds behind the winner, or text such as "+1 LAP" (qualifying sends an array, not used)
enum GapValue: Codable {
    case seconds(Double)
    case text(String)
    case unknown

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let value = try? container.decode(Double.self) {
            self = .seconds(value)
        } else if let value = try? container.decode(String.self) {
            self = .text(value)
        } else {
            self = .unknown
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .seconds(let value): try container.encode(value)
        case .text(let value): try container.encode(value)
        case .unknown: try container.encodeNil()
        }
    }
}

struct OFLap: Codable {
    let driverNumber: Int
    let lapDuration: Double?
    let dateStart: String?
}

/// One tyre stint of one driver (OpenF1 /stints)
struct OFStint: Codable {
    let driverNumber: Int
    let compound: String?
    let lapStart: Int?
    let lapEnd: Int?
}

/// Where a car was (OpenF1 /location, tenths of a metre, about four times a second)
struct OFLocation: Codable {
    let date: String
    let x: Double?
    let y: Double?
}

/// What a car was doing (OpenF1 /car_data, about four times a second)
struct OFCarData: Codable {
    let date: String
    let speed: Double?
    let nGear: Int?
    let throttle: Double?
    let brake: Double?
    /// 10, 12 and 14 mean open. Always null since 2026
    var drs: Int?
}

/// A best lap in seconds: one number (practice) or [Q1, Q2, Q3] with nulls (qualifying, uses the last time set)
struct LapValue: Codable {
    let seconds: Double?

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let one = try? container.decode(Double.self) {
            seconds = one
        } else if let many = try? container.decode([Double?].self) {
            seconds = many.last(where: { $0 != nil }) ?? nil
        } else {
            seconds = nil
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(seconds)
    }
}

// MARK: - Latest session

/// One line of the latest finished session, ready to display (also kept in the cache); position 0 = unclassified
struct BoardRow: Codable, Equatable {
    let position: Int
    let code: String
    var name: String? = nil      // family name; optional so caches from older versions still load
    let colour: String?
    let time: String
    let fastest: Bool?
    var team: String? = nil      // "Red Bull Racing"; optional for the same reason
}

struct SessionBoard: Codable, Equatable {
    let title: String
    let rows: [BoardRow]
    var fastestLap: BoardRow? = nil   // sprint and race: who set the fastest lap, shown under the results
    var circuitKey: Int? = nil        // finds the Grand Prix it belongs to, for a better title
    var year: Int? = nil
    var session: String? = nil        // "Race", "Quali" …
}
