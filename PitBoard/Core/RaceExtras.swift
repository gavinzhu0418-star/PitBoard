import Foundation

// MARK: - Tyres and stints

/// One stint of a race: compound and its first and last lap
struct StintSpan: Codable, Equatable {
    let compound: String   // SOFT, MEDIUM, HARD, INTERMEDIATE, WET (OpenF1 spelling)
    let from: Int
    let to: Int
}

/// The laps a driver pitted on: the last lap of every stint but the final one
func pitLaps(_ stints: [StintSpan]) -> [Int] {
    stints.sorted { $0.from < $1.from }.dropLast().map(\.to)
}

/// [7, 32] → "Pit L7 · L32", [] → "No stop"
func pitText(_ laps: [Int]) -> String {
    laps.isEmpty ? "No stop" : "Pit " + laps.map { "L\($0)" }.joined(separator: " · ")
}

/// Teams that were renamed, mapped to today's name, so an old lap record still gets a colour
func teamLineage(_ constructorId: String) -> String {
    let lineage = ["toro_rosso": "rb", "alphatauri": "rb", "renault": "alpine", "lotus_f1": "alpine",
                   "force_india": "aston_martin", "racing_point": "aston_martin", "sauber": "audi",
                   "alfa": "audi", "brawn": "mercedes"]
    return lineage[constructorId] ?? constructorId
}

// MARK: - What there is to know about one round

/// Who set the lap record, and for which team (Jolpica constructorId)
struct RecordHolder: Codable, Equatable {
    let code: String
    let constructorId: String
}

/// One of the top three in the last race on this circuit, with their stints
struct StrategyRow: Codable {
    let position: Int
    let code: String
    let colour: String?   // that year's team colour (hex)
    let stints: [StintSpan]
}

struct PastStrategy: Codable {
    let place: String     // "Lusail"
    let year: Int
    let laps: Int         // race length, for scaling the bars
    let rows: [StrategyRow]
}

/// Everything extra about one round, cached; every field optional so older caches still load
struct RaceExtras: Codable {
    var facts: CircuitFacts?
    var compounds: [Int]?        // [1, 2, 3] = C1 hard, C2 medium, C3 soft
    var lapLimit: Int?           // laps allowed per set, when Pirelli sets one
    var webCheckedAt: Date?      // last look at formula1.com
    var record: RecordHolder?
    var recordDone: Bool?        // record holder looked up (or there is no record)
    var past: PastStrategy?
    var pastSeason: Int?         // the last race here was looked for up to this season (found or not)
    var weather: [WeatherPoint]? // race start, +1 h, +2 h (Open-Meteo)
    var weatherAt: Date?         // last successful forecast request
}

/// formula1.com: look again every 6 hours until both the circuit facts and the compounds are known. The tyre article
/// only appears in race week, so before that (`wantsTyres` false) only the facts count; next year's pages come
/// without the number of laps, which is worth a look once a day.
func needsWeb(_ extras: RaceExtras?, wantsTyres: Bool, now: Date) -> Bool {
    guard let extras else { return true }
    if extras.facts?.laps != nil && (extras.compounds != nil || !wantsTyres) { return false }
    guard let checked = extras.webCheckedAt else { return true }
    return now.timeIntervalSince(checked) >= (extras.facts == nil || wantsTyres ? 6 : 24) * 3600
}

/// The tyres are announced in the days before the race
func wantsTyres(start: Date, now: Date) -> Bool {
    start.timeIntervalSince(now) < 10 * 86400 && now < start.addingTimeInterval(3 * 3600)
}

/// A look at formula1.com only counts when the server answered; offline, the next sync tries again
func nextWebCheck(previous: Date?, now: Date, reached: Bool) -> Date? {
    reached ? now : previous
}

/// The last race on the circuit of a round is that round itself once it is over, before that one of an earlier season
func latestSeason(before race: Race, now: Date) -> Int {
    let season = Int(race.season) ?? 0
    return race.finishedBy <= now ? season : season - 1
}

/// OpenF1 last race here: once per round and once more when it is over; again on the next sync if it failed
func needsPast(_ extras: RaceExtras?, upTo season: Int) -> Bool {
    extras?.pastSeason != season
}

/// Jolpica record holder: needs the race page's facts first, then once per round
func needsRecord(_ extras: RaceExtras?) -> Bool {
    extras?.facts != nil && extras?.recordDone != true
}

/// The top three of a race with their stints in order; drivers without stint data are left out
func buildPastStrategy(place: String, year: Int, results: [OFResult], drivers: [OFDriver],
                       stints: [OFStint]) -> PastStrategy? {
    var info: [Int: OFDriver] = [:]
    for driver in drivers { info[driver.driverNumber] = driver }
    var byDriver: [Int: [StintSpan]] = [:]
    for stint in stints {
        guard let from = stint.lapStart, let to = stint.lapEnd else { continue }
        byDriver[stint.driverNumber, default: []].append(StintSpan(compound: stint.compound ?? "UNKNOWN", from: from, to: to))
    }
    let podium = results.compactMap { result -> (position: Int, number: Int)? in
        guard let position = result.position, (1...3).contains(position) else { return nil }
        return (position, result.driverNumber)
    }.sorted { $0.position < $1.position }

    var rows: [StrategyRow] = []
    for entry in podium {
        let spans = (byDriver[entry.number] ?? []).sorted { $0.from < $1.from }
        guard !spans.isEmpty else { continue }
        let driver = info[entry.number]
        rows.append(StrategyRow(position: entry.position, code: driver?.nameAcronym ?? "#\(entry.number)",
                                colour: driver?.teamColour, stints: spans))
    }
    guard !rows.isEmpty else { return nil }
    let laps = rows.flatMap { $0.stints.map(\.to) }.max() ?? 0
    return PastStrategy(place: place, year: year, laps: laps, rows: rows)
}

/// The result whose fastest lap equals the record time (else the fastest lap of the race)
func pickRecordHolder(_ results: [RaceResult], time: String) -> RecordHolder? {
    guard let match = results.first(where: { $0.fastestLap?.time?.time == time })
            ?? results.first(where: { $0.fastestLap?.rank == "1" }) else { return nil }
    return RecordHolder(code: match.driver.code ?? fallbackCode(match.driver.familyName),
                        constructorId: match.constructor.constructorId)
}

// MARK: - Race weather (Open-Meteo)

/// The forecast for one hour: WMO weather code and whether it's daylight
struct WeatherPoint: Codable, Equatable {
    let code: Int
    let isDay: Bool
}

/// SF Symbol for a WMO weather code; clear and partly cloudy skies get a moon at night
func weatherSymbol(code: Int, isDay: Bool) -> String {
    switch code {
    case 0, 1: return isDay ? "sun.max.fill" : "moon.stars.fill"
    case 2: return isDay ? "cloud.sun.fill" : "cloud.moon.fill"
    case 3: return "cloud.fill"
    case 45, 48: return "cloud.fog.fill"
    case 51...57: return "cloud.drizzle.fill"
    case 61, 63, 66, 80, 81: return "cloud.rain.fill"
    case 65, 67, 82: return "cloud.heavyrain.fill"
    case 71...77, 85, 86: return "cloud.snow.fill"
    case 95...99: return "cloud.bolt.rain.fill"
    default: return "cloud.fill"
    }
}

/// The same in words, for VoiceOver and the tooltip
func weatherWords(code: Int) -> String {
    switch code {
    case 0, 1: return "Clear"
    case 2: return "Partly cloudy"
    case 3: return "Cloudy"
    case 45, 48: return "Fog"
    case 51...57: return "Drizzle"
    case 61, 63, 66, 80, 81: return "Rain"
    case 65, 67, 82: return "Heavy rain"
    case 71...77, 85, 86: return "Snow"
    case 95...99: return "Thunderstorm"
    default: return "Cloudy"
    }
}

/// The hourly forecast at the race start, one hour in and two hours in (about the finish);
/// nil when any of them is missing, so the panel never shows a partial forecast
func pickRacePoints(times: [Int], codes: [Int?], isDay: [Int?], start: Date) -> [WeatherPoint]? {
    var points: [WeatherPoint] = []
    for offset in [0, 3600, 7200] {
        let moment = Int(start.timeIntervalSince1970) + offset
        guard let index = times.firstIndex(where: { $0 <= moment && moment < $0 + 3600 }),
              index < codes.count, let code = codes[index] else { return nil }
        let day = index < isDay.count ? (isDay[index] ?? 1) : 1
        points.append(WeatherPoint(code: code, isDay: day == 1))
    }
    return points
}

/// Open-Meteo's hourly forecast (decoded with convertFromSnakeCase; times as Unix seconds)
struct ForecastResponse: Decodable {
    let hourly: Hourly

    struct Hourly: Decodable {
        let time: [Int]
        let weatherCode: [Int?]
        let isDay: [Int?]
    }
}

/// Ask for the forecast only when the race starts within 15 days (Open-Meteo looks 16 days ahead) and
/// hasn't finished, at most once an hour
func needsWeather(_ extras: RaceExtras?, start: Date, now: Date) -> Bool {
    guard now < start.addingTimeInterval(2 * 3600), start.timeIntervalSince(now) < 15 * 86400 else { return false }
    guard let fetched = extras?.weatherAt else { return true }
    return now.timeIntervalSince(fetched) >= 3600
}
