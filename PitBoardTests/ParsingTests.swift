import Foundation
import Testing
@testable import PitBoard

@Suite struct DateTests {
    @Test func readsEverySpellingOfADate() {
        #expect(isoDate("1970-01-01T00:00:00Z")?.timeIntervalSince1970 == 0)
        #expect(isoDate("2024-02-29T12:00:00Z")?.timeIntervalSince1970 == 1_709_208_000)
        #expect(isoDate("2027-03-14T15:00:00+00:00") == moment("2027-03-14 15:00"))
        #expect(isoDate("2027-03-14T18:00:00+03:00") == moment("2027-03-14 15:00"))
        #expect(isoDate("2027-03-14T09:30:00-0530") == moment("2027-03-14 15:00"))
        #expect(isoDate("2027-03-14T15:00:00") == moment("2027-03-14 15:00"))
        #expect(isoDate("tomorrow") == nil)
        #expect(isoDate("2027-13-14T15:00:00Z") == nil)
    }

    @Test func keepsFractionsOfASecond() throws {
        let date = try #require(isoDate("2025-04-12T17:08:36.387000+00:00"))
        #expect(abs(date.timeIntervalSince(moment("2025-04-12 17:08")) - 36.387) < 0.0001)
    }

    @Test func aSessionWithoutATimeCountsAsNoon() throws {
        let slot = try #require(makeDate("2027-03-14", nil))
        #expect(slot.date == moment("2027-03-14 12:00"))
        #expect(!slot.timeKnown)
        #expect(makeDate("2027-03-14", "15:00:00Z")?.timeKnown == true)
        #expect(makeDate("soon", nil) == nil)
    }
}

@Suite struct AnswerTests {
    @Test func readsACalendar() throws {
        let json = """
        {"MRData":{"RaceTable":{"season":"2027","Races":[{"season":"2027","round":"1","raceName":"Bahrain Grand Prix",
        "Circuit":{"circuitId":"bahrain","circuitName":"Bahrain International Circuit","Location":{"lat":"26.03","long":"50.51","locality":"Sakhir","country":"Bahrain"}},
        "date":"2027-03-14","time":"15:00:00Z","FirstPractice":{"date":"2027-03-12","time":"11:30:00Z"},"Qualifying":{"date":"2027-03-13","time":"15:00:00Z"}}]}}}
        """
        let races = try JSONDecoder().decode(ScheduleResponse.self, from: Data(json.utf8)).races
        #expect(races.map(\.raceName) == ["Bahrain Grand Prix"])
        #expect(races[0].sessions.map(\.name) == ["FP1", "Quali", "Race"])
    }

    @Test func aSeasonWithoutStandingsIsEmpty() throws {
        let json = #"{"MRData":{"StandingsTable":{"season":"2027","StandingsLists":[]}}}"#
        #expect(try JSONDecoder().decode(StandingsResponse<DriverStanding>.self, from: Data(json.utf8)).items.isEmpty)
    }

    @Test func lapTimesComeAloneOrInThrees() throws {
        #expect(try decoded(LapValue.self, "88.1").seconds == 88.1)
        #expect(try decoded(LapValue.self, "[90.2, 89.5, null]").seconds == 89.5)
        #expect(try decoded(LapValue.self, "[null, null, null]").seconds == nil)
    }

    @Test func gapsAreSecondsOrWords() throws {
        func gap(_ json: String) throws -> String {
            raceGap(try decoded(OFResult.self, #"{"driver_number":1,"position":2,\#(json)}"#), winner: false)
        }
        #expect(try gap(#""gap_to_leader":5.1234"#) == "+5.123s")
        #expect(try gap(#""gap_to_leader":"+1 LAP""#) == "+1 Lap")
        #expect(try gap(#""gap_to_leader":"+2 LAPS""#) == "+2 Laps")
        #expect(try gap(#""gap_to_leader":null,"dnf":true"#) == "DNF")
        #expect(try gap(#""gap_to_leader":null"#) == "—")
    }
}

/// formula1.com is written for people, so it is read with care: rather nothing than something wrong.
@Suite struct RacePageTests {
    @Test func dropsEverythingThatIsNotText() {
        #expect(plainText("<script>var a = 1 < 2;</script><p>Miami&nbsp;&amp;&#32;<b>Monza</b></p>") == "Miami &\nMonza")
        #expect(plainText("<p>a</p><style>b{}</style><p>c</p>") == "a\nc")
        #expect(decodeEntities("P&#233;rez &quot;Checo&quot; &unknown;") == "Pérez \"Checo\" &unknown;")
        #expect(decodeEntities("S&#xE3;o Paulo") == "São Paulo")
    }

    @Test func findsTheFactsAboutACircuit() throws {
        let page = "Circuit Length\n5.412\nkm\nFirst Grand Prix\n2004\nNumber of Laps\n57\nFastest lap time\n1:31.447\nPedro de la Rosa (2005)\nRace Distance"
        let facts = try #require(parseCircuitFacts(page))
        #expect(facts == CircuitFacts(length: "5.412 km", laps: 57, recordTime: "1:31.447", recordName: "Pedro de la Rosa", recordYear: 2005))
    }

    @Test func aMissingNumberOfLapsStaysMissing() throws {
        // Next year's pages have the label already, but not the number. The next digits belong to the lap record.
        let page = "Circuit Length\n5.412 km\nNumber of Laps\nFastest lap time\n1:31.447\nPedro de la Rosa (2005)"
        let facts = try #require(parseCircuitFacts(page))
        #expect(facts.laps == nil)
        #expect(facts.recordTime == "1:31.447")
        #expect(parseCircuitFacts("Nothing to see here") == nil)
    }

    @Test func findsTheThreeCompounds() {
        #expect(parseCompounds("The C3 is the hard, the C4 the medium and the C5 the soft.") == [3, 4, 5])
        #expect(parseCompounds("the softest, the C3, then the C1 and the C2") == [1, 2, 3])
        #expect(parseCompounds("C1 and C2, but nothing about a third one") == nil)
        #expect(parseCompounds("C1 " + String(repeating: "x ", count: 200) + "C2 C3") == nil)
        #expect(compoundLabels([1, 2, 3]) == ["C1 H", "C2 M", "C3 S"])
    }

    @Test func findsALimitPerSet() {
        #expect(parseLapLimit("a maximum stint length of 27 laps") == 27)
        #expect(parseLapLimit("explained-why-theres-a-25-lap-limit-on-tyres") == 25)
        #expect(parseLapLimit("The race is 57 laps long") == nil)
    }

    @Test func onlyLooksAtArticlesAboutThisRace() {
        let page = """
        <a href="/en/latest/article/what-tyres-will-the-teams-and-drivers-have-for-the-2027-japanese-grand.abc">
        <a href="/en/latest/article/what-tyres-will-the-teams-and-drivers-have-for-the-2027-bahrain-grand.def">
        <a href="/en/latest/article/explained-why-theres-a-27-lap-limit-for-the-qatar-grand-prix.ghi">
        """
        #expect(tyreArticleURL(in: page, season: 2027, raceKey: "bahrain")?.lastPathComponent.hasSuffix(".def") == true)
        #expect(tyreArticleURL(in: page, season: 2027, raceKey: "miami") == nil)
        #expect(lapLimitFromLinks(in: page, raceKey: "qatar") == 27)
        #expect(lapLimitFromLinks(in: page, raceKey: "bahrain") == nil)
        #expect(raceKey("São Paulo Grand Prix") == "sao-paulo")
        #expect(raceKey("Bahrain Grand Prix in Malaysia") == "bahrain")
    }

    @Test func knowsWhereARaceHasItsPage() {
        #expect(TrackMap.pageSlugs(makeRace()) == ["bahrain"])
        #expect(TrackMap.pageSlugs(makeRace(name: "Las Vegas Grand Prix", circuit: "vegas")).first == "las-vegas")
        #expect(TrackMap.pageSlugs(makeRace(name: "Abu Dhabi Grand Prix", circuit: "yas_marina")).first == "united-arab-emirates")
    }
}
