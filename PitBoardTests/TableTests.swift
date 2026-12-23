import Foundation
import Testing
@testable import PitBoard

@Suite struct ChampionshipTests {
    @Test func countsThePointsThatAreLeft() {
        let races = [makeRace(2027, 1), makeRace(2027, 2, friday: "2027-03-19", saturday: "2027-03-20", sunday: "2027-03-21", hasSprint: true)]
        // Everything is still to come
        var left = pointsStillAvailable(races: races, standingsRound: 0, now: moment("2027-03-01 00:00"))
        #expect(left.driver == 58 && left.team == 101)
        // The first race is over and counted
        left = pointsStillAvailable(races: races, standingsRound: 1, now: moment("2027-03-15 00:00"))
        #expect(left.driver == 33 && left.team == 58)
        // Both are over, but the standings don't have the second one yet
        left = pointsStillAvailable(races: races, standingsRound: 1, now: moment("2027-03-25 00:00"))
        #expect(left.driver == 33 && left.team == 58)
        left = pointsStillAvailable(races: races, standingsRound: 2, now: moment("2027-03-25 00:00"))
        #expect(left.driver == 0 && left.team == 0)
    }

    @Test func aPlaceIsSafeWhenNobodyCanTakeIt() {
        #expect(lockedPositions([100, 60, 50, 20], available: 25) == [1, 4])
        #expect(lockedPositions([100, 75, 50], available: 25) == [])   // equal points could go either way
        #expect(lockedPositions([100, 99, 98], available: 0) == [1, 2, 3])
        #expect(lockedPositions([], available: 10).isEmpty)
    }

    /// OpenF1 has colours for drivers only. A driver who changed teams must not give his new team's colour to the old one.
    @Test func findsTheColoursOfTheTeams() {
        let standings = Standings(season: 2026, round: 5, drivers: [
            makeStanding("LAW", 20, teams: ["red_bull", "rb"], position: 1), makeStanding("VER", 90, teams: ["red_bull"], position: 2),
            makeStanding("LIN", 10, teams: ["rb"], position: 3)
        ], teams: [])
        let colours = ["LAW": "6692FF", "VER": "3671C6", "LIN": "6692FF"]
        let paints = teamPaints(standings, driverPaints: colours)
        #expect(paints == ["red_bull": Paint(0x3671C6), "rb": Paint(0x6692FF)])
        #expect(currentTeam(standings.drivers[0], paints: paints, driverPaints: colours)?.constructorId == "rb")
        #expect(teamPaints(nil, driverPaints: colours).isEmpty)
    }

    @Test func theFirstThreeAreDecidedAtTheEnd() {
        let standings = Standings(season: 2026, round: 1, drivers: [
            makeStanding("ANT", 442, teams: ["mercedes"], position: 1), makeStanding("VER", 341, teams: ["red_bull"], position: 2),
            makeStanding("RUS", 294, teams: ["mercedes"], position: 3), makeStanding("NOR", 284, teams: ["mclaren"], position: 4)
        ], teams: [TeamStanding(position: "1", points: "736", constructor: StandingConstructor(constructorId: "mercedes", name: "Mercedes")),
                   TeamStanding(position: "2", points: "116", constructor: StandingConstructor(constructorId: "rb", name: "RB F1 Team"))])
        let seasons = [Season(year: 2026, races: [makeRace(2026, 1, sunday: "2026-12-06")])]
        let table = makeStandings(standings, seasons: seasons, driverPaints: [:], now: moment("2026-12-23 00:00"))
        #expect(table.title == "2026 final")
        #expect(table.drivers.map(\.isDecided) == [true, true, true, false])
        #expect(table.teams.map(\.isDecided) == [true, false])
        #expect(table.teams.map(\.name) == ["Mercedes", "Racing Bulls"])
        #expect(table.teams[0].detail == "Ant · Rus")
        #expect(table.teams.map(\.logo?.team) == ["mercedes", "racingbulls"])
        #expect(table.drivers.map(\.logo?.team) == ["mercedes", "redbullracing", "mercedes", "mclaren"])

        let before = makeStandings(Standings(season: 2026, round: 0, drivers: standings.drivers, teams: standings.teams), seasons: seasons,
                                   driverPaints: [:], now: moment("2026-12-01 00:00"))
        #expect(before.title == "2026")
        #expect(before.drivers.map(\.isDecided) == [true, true, false, false])   // 25 points to go: third place is still open
    }

    /// Without the calendar nobody knows how many points are left.
    @Test func nothingIsDecidedWithoutACalendar() {
        let standings = Standings(season: 2026, round: 1, drivers: [makeStanding("ANT", 442, teams: ["mercedes"], position: 1)], teams: [])
        #expect(makeStandings(standings, seasons: [], driverPaints: [:]).drivers[0].isDecided == false)
        #expect(makeStandings(standings, seasons: [Season(year: 2027, races: [makeRace()])], driverPaints: [:]).drivers[0].isDecided)
    }
}

@Suite struct ResultTests {
    private let drivers = [
        OFDriver(driverNumber: 1, nameAcronym: "NOR", lastName: "Norris", teamName: "McLaren", teamColour: "FF8000"),
        OFDriver(driverNumber: 3, nameAcronym: "VER", lastName: "Verstappen", teamName: "Red Bull Racing", teamColour: "3671C6"),
        OFDriver(driverNumber: 11, nameAcronym: "PER", lastName: "Perez", teamName: nil, teamColour: nil)
    ]

    private func results(_ json: String) throws -> [OFResult] { try decoded([OFResult].self, json) }

    @Test func aRaceGoesByClassification() throws {
        let session = makeSession("Race")
        let answer = OpenF1.buildBoard(session: session, drivers: drivers, results: try results("""
        [{"position":2,"driver_number":1,"gap_to_leader":1.672},{"position":1,"driver_number":3,"duration":5256.635,"gap_to_leader":0},
         {"position":null,"driver_number":11,"dnf":true}]
        """), laps: [OFLap(driverNumber: 1, lapDuration: 88.2, dateStart: nil), OFLap(driverNumber: 3, lapDuration: 87.335, dateStart: nil),
                     OFLap(driverNumber: 3, lapDuration: nil, dateStart: nil)])
        #expect(answer.board.rows.map(\.code) == ["VER", "NOR", "PER"])
        #expect(answer.board.rows.map(\.time) == ["1:27:36.635", "+1.672s", "DNF"])
        #expect(answer.board.rows.map(\.position) == [1, 2, 0])
        #expect(answer.board.fastestLap?.code == "VER")
        #expect(answer.board.fastestLap?.time == "1:27.335")
        #expect(answer.colours == ["NOR": "FF8000", "VER": "3671C6"])

        let table = makeResult(answer.board, seasons: [Season(year: 2026, races: [makeRace(2026, 1)])], names: ["PER": "Pérez"])
        #expect(table.title == "Bahrain · Race")
        #expect(table.podium.map(\.code) == ["VER", "NOR"])
        #expect(table.others.map(\.name) == ["Pérez"])
        #expect(table.others.map(\.position) == ["–"])
        #expect(table.rows.map(\.logo?.team) == ["redbullracing", "mclaren", nil])
        #expect(table.fastestLap?.logo?.year == 2026)
    }

    @Test func practiceGoesByBestLap() throws {
        let board = OpenF1.buildBoard(session: makeSession("Practice 1"), drivers: drivers, results: try results("""
        [{"position":1,"driver_number":1,"duration":90.5},{"position":2,"driver_number":3,"duration":90.1},{"position":3,"driver_number":11,"duration":null}]
        """), laps: []).board
        #expect(board.title == "Sakhir · FP1")
        #expect(board.rows.map(\.code) == ["VER", "NOR", "PER"])
        #expect(board.rows.map(\.time) == ["1:30.100", "1:30.500", "—"])
        #expect(board.rows.map(\.fastest) == [true, false, false])
        #expect(board.fastestLap == nil)
    }

    @Test func qualifyingShowsTheLastTimeSet() throws {
        let board = OpenF1.buildBoard(session: makeSession("Qualifying"), drivers: drivers, results: try results("""
        [{"position":2,"driver_number":1,"duration":[90.5,90.2,null]},{"position":1,"driver_number":3,"duration":[90.4,90.1,89.8]}]
        """), laps: []).board
        #expect(board.rows.map(\.time) == ["1:29.800", "1:30.200"])
        #expect(board.session == "Quali")
    }

    @Test func theWinnerIsAtTheLineFirst() {
        func sprint(_ times: [String]) -> [Double] {
            ResultTable(rows: times.enumerated().map { index, time in
                ResultRow(id: "\(index)", position: "\(index + 1)", code: "", name: "", paint: .neutral, logo: nil, time: time, isFastest: false)
            }).sprint.map { ($0 * 1000).rounded() / 1000 }
        }
        #expect(sprint(["1:27:36.635", "+1.500s", "+2.400s"]) == [1, 0.75, 0.6])   // three seconds are half of the way
        #expect(sprint(["1:27:36.635", "+10.000s", "+40.000s"]) == [1, 0.875, 0.5])
        #expect(sprint(["1:27:36.635", "+20.000s", "+1 Lap"]) == [1, 0.5, 0.5])
        #expect(sprint(["1:29.800", "1:29.860", "1:30.100"]) == [1, 0.9, 0.5])
        #expect(sprint(["1:29.800", "—"]) == [1, 0.5])
        #expect(sprint([]).isEmpty)
        #expect(seconds("1:27:36.635") == 5256.635 && seconds("DNF") == nil)
    }

    @Test func theTopThreeAndTheirTyres() throws {
        let past = try #require(buildPastStrategy(place: "Sakhir", year: 2025, results: try results("""
        [{"position":1,"driver_number":1},{"position":2,"driver_number":3},{"position":3,"driver_number":11},{"position":4,"driver_number":5}]
        """), drivers: drivers, stints: [
            OFStint(driverNumber: 1, compound: "MEDIUM", lapStart: 15, lapEnd: 57), OFStint(driverNumber: 1, compound: "SOFT", lapStart: 1, lapEnd: 14),
            OFStint(driverNumber: 3, compound: nil, lapStart: 1, lapEnd: 57)
        ]))
        #expect(past.laps == 57)
        #expect(past.rows.map(\.code) == ["NOR", "VER"])   // nothing is known about the third one
        #expect(past.rows[0].stints.map(\.compound) == ["SOFT", "MEDIUM"])
        #expect(pitText(pitLaps(past.rows[0].stints)) == "Pit L14")
        #expect(pitText(pitLaps(past.rows[1].stints)) == "No stop")
        #expect(buildPastStrategy(place: "", year: 2025, results: [], drivers: [], stints: []) == nil)
    }

    @Test func findsWhoHoldsTheRecord() throws {
        let json = """
        {"MRData":{"RaceTable":{"Races":[{"round":"4","Results":[
        {"Driver":{"driverId":"rosa","code":"DLR","familyName":"de la Rosa"},"Constructor":{"constructorId":"mclaren","name":"McLaren"},"FastestLap":{"rank":"1","Time":{"time":"1:31.447"}}},
        {"Driver":{"driverId":"alonso","familyName":"Alonso"},"Constructor":{"constructorId":"renault","name":"Renault"},"FastestLap":{"rank":"2","Time":{"time":"1:31.713"}}}]}]}}}
        """
        let results = try JSONDecoder().decode(ResultsResponse.self, from: Data(json.utf8)).results
        #expect(pickRecordHolder(results, time: "1:31.713") == RecordHolder(code: "ALO", constructorId: "renault"))
        #expect(pickRecordHolder(results, time: "1:30.000")?.code == "DLR")
        #expect(pickRecordHolder([], time: "1:30.000") == nil)
        #expect(teamLineage("renault") == "alpine")
    }
}
