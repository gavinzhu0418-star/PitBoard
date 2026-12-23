import Foundation
@testable import PitBoard

/// A moment in UTC: "2027-03-14 15:00"
func moment(_ text: String) -> Date {
    isoDate(text.replacingOccurrences(of: " ", with: "T") + ":00Z")!
}

func decoded<T: Decodable>(_ type: T.Type, _ json: String) throws -> T {
    let decoder = JSONDecoder()
    decoder.keyDecodingStrategy = .convertFromSnakeCase
    return try decoder.decode(type, from: Data(json.utf8))
}

/// A race weekend: practice on Friday, qualifying on Saturday, the race on Sunday
func makeRace(_ season: Int = 2027, _ round: Int = 1, name: String = "Bahrain Grand Prix", circuit: String? = "bahrain",
              friday: String = "2027-03-12", saturday: String = "2027-03-13", sunday: String = "2027-03-14",
              time: String? = "15:00:00Z", hasSprint: Bool = false) -> Race {
    Race(season: "\(season)", round: "\(round)", raceName: name,
         circuit: Circuits.named(circuit)?.asCircuit ?? Circuit(circuitId: circuit, circuitName: "Somewhere", location: nil),
         date: sunday, time: time,
         fp1: Slot(date: friday, time: "11:30:00Z"), fp2: hasSprint ? nil : Slot(date: friday, time: "15:00:00Z"),
         fp3: hasSprint ? nil : Slot(date: saturday, time: "11:30:00Z"),
         sprintQualifying: hasSprint ? Slot(date: friday, time: "15:30:00Z") : nil,
         sprint: hasSprint ? Slot(date: saturday, time: "11:00:00Z") : nil,
         qualifying: Slot(date: saturday, time: "15:00:00Z"))
}

func makeSession(_ name: String, key: Int = 1, circuit: Int? = 63, year: Int = 2026, location: String? = "Sakhir", country: String? = "Bahrain") -> OFSession {
    OFSession(sessionKey: key, sessionName: name, dateStart: nil, dateEnd: nil, meetingKey: 1, circuitKey: circuit, location: location,
              countryName: country, circuitShortName: location, year: year, isCancelled: false)
}

func makeStanding(_ code: String, _ points: Double, teams: [String], position: Int? = nil) -> DriverStanding {
    DriverStanding(position: position.map(String.init), points: "\(points)", driver: StandingDriver(driverId: code.lowercased(), code: code, familyName: code.capitalized),
                   constructors: teams.map { StandingConstructor(constructorId: $0, name: $0.capitalized) })
}

/// Throws the same numbers every time
struct Dice: RandomNumberGenerator {
    private var state: UInt64 = 42

    mutating func next() -> UInt64 {
        state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        return state ^ (state >> 33)
    }
}
