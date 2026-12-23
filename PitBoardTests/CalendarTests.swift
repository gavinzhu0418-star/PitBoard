import Foundation
import Testing
@testable import PitBoard

@Suite struct WeekendTests {
    @Test func aRoundIsOverThreeHoursAfterItsStart() {
        let first = makeRace(2027, 1), second = makeRace(2027, 2, name: "Saudi Arabian Grand Prix", circuit: "jeddah", sunday: "2027-03-21")
        let seasons = [Season(year: 2027, races: [first, second])]
        #expect(pick(seasons, now: moment("2027-03-14 17:59")).current?.race == first)
        let after = pick(seasons, now: moment("2027-03-14 18:01"))
        #expect(after.current?.race == second)
        #expect(after.previous == first)
        let atTheEnd = pick(seasons, now: moment("2027-03-22 00:00"))
        #expect(atTheEnd.current == nil)
        #expect(atTheEnd.previous == second)
    }

    /// The finale of one year is followed by the first round of the next one.
    @Test func goesOnToTheNextSeason() {
        let finale = makeRace(2026, 23, name: "Abu Dhabi Grand Prix", circuit: "yas_marina", sunday: "2026-12-06")
        let seasons = [Season(year: 2027, races: [makeRace()]), Season(year: 2026, races: [finale])]
        #expect(pick(seasons, now: moment("2026-12-23 00:00")).current?.race.season == "2027")
    }

    @Test func knowsWhatIsNextAndWhatIsLive() {
        let race = makeRace()
        #expect(race.stage(at: moment("2027-03-01 00:00")) == .upcoming(0))
        #expect(race.stage(at: moment("2027-03-12 11:30")) == .live(0))
        #expect(race.stage(at: moment("2027-03-12 12:30")) == .upcoming(1))
        #expect(race.stage(at: moment("2027-03-14 16:59")) == .live(4))
        #expect(race.stage(at: moment("2027-03-14 17:00")) == .finished)
    }

    /// The time of a race may not be fixed yet. Then nobody can say that it is live.
    @Test func withoutATimeNothingIsLive() {
        let race = makeRace(time: nil)
        #expect(race.sessions.last?.timeKnown == false)
        #expect(race.stage(at: moment("2027-03-14 11:30")) == .upcoming(4))
        #expect(race.stage(at: moment("2027-03-14 12:30")) != .live(4))
    }

    @Test func aSprintWeekendHasOtherSessions() {
        #expect(makeRace(hasSprint: true).sessions.map(\.name) == ["FP1", "Sprint Quali", "Sprint", "Quali", "Race"])
        #expect(makeRace().sessions.map(\.name) == ["FP1", "FP2", "FP3", "Quali", "Race"])
    }

    @Test(arguments: [("2027-03-08 12:00", 0), ("2027-03-09 12:00", 0), ("2027-03-10 12:00", 1), ("2027-03-11 12:00", 2), ("2027-03-13 23:00", 4),
                      ("2027-03-14 01:00", 5), ("2027-03-14 17:30", 5), ("2027-03-14 18:30", 0)])
    func oneMoreLightEveryDay(now: String, lights: Int) throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "UTC"))
        #expect(makeRace().startLights(at: moment(now), calendar: calendar) == lights)
    }

    @Test func splitsTheNameOfARace() {
        func parts(_ name: String) -> [String] {
            let parts = makeRace(name: name).titleParts
            return [parts.name, parts.rest]
        }
        #expect(parts("Bahrain Grand Prix") == ["Bahrain", "Grand Prix"])
        #expect(parts("Bahrain Grand Prix in Malaysia") == ["Bahrain", "Grand Prix in Malaysia"])
        #expect(parts("Indianapolis 500") == ["Indianapolis 500", ""])
    }

    @Test @MainActor func theLineFollowsTheWeekend() {
        let sessions = makeRace().sessions
        let column = Schedule.width(of: 5)
        #expect(HeroText.progress(of: sessions, at: moment("2027-03-12 11:00")) == 0)
        #expect(HeroText.progress(of: sessions, at: moment("2027-03-12 13:15")) == column / 2)
        #expect(HeroText.progress(of: sessions, at: moment("2027-03-13 15:00")) == column * 3)
        #expect(HeroText.progress(of: sessions, at: moment("2027-03-20 00:00")) == HeroLayout.size.width - HeroLayout.margin)
        #expect(HeroText.progress(of: [], at: moment("2027-03-20 00:00")) == 0)
    }
}

@Suite struct TimeTextTests {
    @Test func countsDown() {
        func numbers(_ remaining: Remaining) -> [Int] { [remaining.days, remaining.hours, remaining.minutes, remaining.seconds] }
        let end = moment("2027-03-12 11:30")
        let left = Remaining(until: end, now: moment("2027-03-10 09:14").addingTimeInterval(55))
        #expect(numbers(left) == [2, 2, 15, 5])
        let over = Remaining(until: end, now: moment("2027-03-12 11:31"))
        #expect(numbers(over) == [0, 0, 0, 0])
    }

    @Test func writesTimes() {
        #expect(countdown(30) == "<1m")
        #expect(countdown(12 * 60) == "12m")
        #expect(countdown(5 * 3600 + 20 * 60) == "5h 20m")
        #expect(countdown(51 * 3600) == "2d 3h")
        #expect(lapText(84.567) == "1:24.567")
        #expect(lapText(59.9996) == "1:00.000")
        #expect(lapText(58.1) == "58.100")
        #expect(raceTime(5504.742) == "1:31:44.742")
        #expect(raceTime(1844.2) == "30:44.200")
        #expect(reactionText(0.2364) == "0.236")
    }
}

/// Jolpica adds a new season late, so OpenF1's meetings have to do.
@Suite struct OpenF1CalendarTests {
    private func meeting(_ key: Int, _ name: String, circuit: Int, start: String, isCancelled: Bool = false) -> OFMeeting {
        OFMeeting(meetingKey: key, meetingName: name, location: "Somewhere", countryName: "Bahrain", circuitKey: circuit,
                  circuitShortName: "Short", dateStart: start, isCancelled: isCancelled)
    }

    private func session(_ name: String, _ meeting: Int, _ start: String, isCancelled: Bool = false) -> OFSession {
        OFSession(sessionKey: 1, sessionName: name, dateStart: start, dateEnd: nil, meetingKey: meeting, circuitKey: nil, location: nil,
                  countryName: nil, circuitShortName: nil, year: 2027, isCancelled: isCancelled)
    }

    @Test func buildsASeason() throws {
        let season = OpenF1.buildSeason(year: 2027, meetings: [
            meeting(3, "Australian Grand Prix", circuit: 10, start: "2027-04-02T00:00:00+00:00"),
            meeting(1, "Pre-Season Testing", circuit: 63, start: "2027-02-20T00:00:00+00:00"),
            meeting(2, "Bahrain Grand Prix", circuit: 63, start: "2027-03-12T00:00:00+00:00"),
            meeting(4, "Lost Grand Prix", circuit: 63, start: "2027-05-01T00:00:00+00:00", isCancelled: true),
            meeting(5, "Secret Grand Prix", circuit: 63, start: "2027-06-01T00:00:00+00:00")
        ], sessions: [
            session("Practice 1", 1, "2027-02-20T07:00:00+00:00"), session("Race", 1, "2027-02-22T07:00:00+00:00"),
            session("Practice 1", 2, "2027-03-12T14:30:00+03:00"), session("Sprint Qualifying", 2, "2027-03-12T18:30:00+03:00"),
            session("Practice 2", 2, "2027-03-12T18:30:00+03:00", isCancelled: true),
            session("Race", 2, "2027-03-14T18:00:00+03:00"), session("Race", 3, "2027-04-04T14:00:00+10:00"),
            session("Race", 4, "2027-05-03T14:00:00+00:00"), session("Practice 1", 5, "2027-06-01T14:00:00+00:00")
        ])
        // In order, and without tests, cancelled meetings and meetings that have no race yet
        #expect(season.races.map(\.raceName) == ["Bahrain Grand Prix", "Australian Grand Prix"])
        #expect(season.races.map(\.round) == ["1", "2"])
        let race = try #require(season.races.first)
        #expect(race.startsAt == moment("2027-03-14 15:00"))
        #expect(race.sessions.map(\.name) == ["FP1", "Sprint Quali", "Race"])
        #expect(race.circuit.circuitId == "bahrain")
        #expect(race.circuit.location?.locality == "Sakhir")
    }

    @Test func recognisesACircuit() {
        #expect(makeRace().isAtCircuit(of: makeSession("Race", circuit: 63)))
        #expect(!makeRace().isAtCircuit(of: makeSession("Race", circuit: 10)))
        // Without a key the names decide, and the country alone is not enough.
        #expect(sameCircuit(id: "spa", locality: "Spa", country: "Belgium", ofCircuit: "Spa-Francorchamps", ofLocation: "Spa-Francorchamps", ofCountry: "Belgium"))
        #expect(sameCircuit(id: "villeneuve", locality: "Montreal", country: "Canada", ofCircuit: "Montreal", ofLocation: "Montréal", ofCountry: "Canada"))
        #expect(sameCircuit(id: "americas", locality: "Austin", country: "USA", ofCircuit: "Austin", ofLocation: "Austin", ofCountry: "United States"))
        #expect(!sameCircuit(id: "madring", locality: "Madrid", country: "Spain", ofCircuit: "Catalunya", ofLocation: "Barcelona", ofCountry: "Spain"))
    }
}

/// What is asked for, and when it is asked for again
@Suite struct RequestTests {
    private let start = moment("2027-03-14 15:00")

    @Test func tyresAreOfInterestInRaceWeek() {
        #expect(!wantsTyres(start: start, now: moment("2027-03-01 00:00")))
        #expect(wantsTyres(start: start, now: moment("2027-03-08 00:00")))
        #expect(!wantsTyres(start: start, now: moment("2027-03-14 18:30")))
    }

    @Test func asksForThePageUntilEverythingIsKnown() {
        let now = moment("2027-03-10 12:00")
        #expect(needsWeb(nil, wantsTyres: true, now: now))
        var extras = RaceExtras(facts: CircuitFacts(length: "5.412 km", laps: 57), webCheckedAt: now.addingTimeInterval(-7 * 3600))
        #expect(needsWeb(extras, wantsTyres: true, now: now))
        #expect(!needsWeb(extras, wantsTyres: false, now: now))
        extras.webCheckedAt = now.addingTimeInterval(-3600)
        #expect(!needsWeb(extras, wantsTyres: true, now: now))
        extras.webCheckedAt = nil
        extras.compounds = [1, 2, 3]
        #expect(!needsWeb(extras, wantsTyres: true, now: now))
        #expect(nextWebCheck(previous: nil, now: now, reached: false) == nil)
        #expect(nextWebCheck(previous: nil, now: now, reached: true) == now)
    }

    @Test func aRoundThatIsOverIsTheLastRaceHere() {
        let race = makeRace()
        #expect(latestSeason(before: race, now: moment("2027-03-14 16:00")) == 2026)
        #expect(latestSeason(before: race, now: moment("2027-03-14 18:00")) == 2027)
        #expect(needsPast(nil, upTo: 2026))
        #expect(!needsPast(RaceExtras(pastSeason: 2026), upTo: 2026))
        #expect(needsPast(RaceExtras(pastSeason: 2026), upTo: 2027))
    }

    @Test func theForecastGoesFifteenDaysAhead() {
        #expect(!needsWeather(nil, start: start, now: moment("2027-02-20 00:00")))
        #expect(needsWeather(nil, start: start, now: moment("2027-03-10 00:00")))
        #expect(!needsWeather(nil, start: start, now: moment("2027-03-14 17:30")))
        let fresh = RaceExtras(weatherAt: moment("2027-03-10 00:00"))
        #expect(!needsWeather(fresh, start: start, now: moment("2027-03-10 00:30")))
        #expect(needsWeather(fresh, start: start, now: moment("2027-03-10 01:00")))
    }

    @Test func picksTheHoursOfTheRace() {
        let first = Int(start.timeIntervalSince1970) - 3600
        let times = (0..<5).map { first + $0 * 3600 }
        #expect(pickRacePoints(times: times, codes: [0, 2, 61, 95, 3], isDay: [1, 1, 1, 0, 0], start: start.addingTimeInterval(600))
            == [WeatherPoint(code: 2, isDay: true), WeatherPoint(code: 61, isDay: true), WeatherPoint(code: 95, isDay: false)])
        #expect(pickRacePoints(times: times, codes: [0, 2, nil, 95, 3], isDay: [1, 1, 1, 0, 0], start: start) == nil)
        #expect(pickRacePoints(times: Array(times.prefix(3)), codes: [0, 2, 61], isDay: [1, 1, 1], start: start) == nil)
    }
}
