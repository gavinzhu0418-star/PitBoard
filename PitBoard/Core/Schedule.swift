import Foundation

// MARK: - Time

struct Session: Equatable {
    let name: String
    let start: Date
    let timeKnown: Bool
    let minutes: Double
    var end: Date { start.addingTimeInterval(minutes * 60) }
}

/// "2026-11-29T16:00:00Z", "2026-11-28T15:30:00+00:00", with or without fractions of a second.
/// Read by hand: a lap of telemetry has 700 of these, with six decimals that not every formatter accepts.
func isoDate(_ text: String) -> Date? {
    let bytes = Array(text.utf8)
    func number(_ from: Int, _ count: Int) -> Int? {
        guard from + count <= bytes.count else { return nil }
        var value = 0
        for byte in bytes[from..<(from + count)] {
            guard (48...57).contains(byte) else { return nil }
            value = value * 10 + Int(byte) - 48
        }
        return value
    }
    guard bytes.count >= 19, bytes[4] == 45, bytes[7] == 45, bytes[13] == 58, bytes[16] == 58,
          let year = number(0, 4), let month = number(5, 2), let day = number(8, 2),
          let hour = number(11, 2), let minute = number(14, 2), let second = number(17, 2),
          (1...12).contains(month), (1...31).contains(day), hour < 24, minute < 60, second <= 60 else { return nil }

    var index = 19
    var fraction = 0.0
    if index < bytes.count, bytes[index] == 46 {
        index += 1
        var unit = 0.1
        while index < bytes.count, (48...57).contains(bytes[index]) {
            fraction += Double(bytes[index] - 48) * unit
            unit /= 10
            index += 1
        }
    }
    var offset = 0
    if index < bytes.count, bytes[index] == 43 || bytes[index] == 45 {   // "+03:00", "-0600"
        guard let hours = number(index + 1, 2) else { return nil }
        let colon = index + 3 < bytes.count && bytes[index + 3] == 58
        offset = (hours * 60 + (number(index + (colon ? 4 : 3), 2) ?? 0)) * 60 * (bytes[index] == 45 ? -1 : 1)
    }

    // Days since 1970 in the Gregorian calendar, counted in years that start in March
    let y = month <= 2 ? year - 1 : year
    let era = y / 400
    let yearOfEra = y - era * 400
    let dayOfYear = (153 * (month + (month > 2 ? -3 : 9)) + 2) / 5 + day - 1
    let days = era * 146_097 + yearOfEra * 365 + yearOfEra / 4 - yearOfEra / 100 + dayOfYear - 719_468
    let seconds = days * 86400 + hour * 3600 + minute * 60 + second - offset
    return Date(timeIntervalSince1970: Double(seconds) + fraction)
}

/// "2026-11-29" + "16:00:00Z" → Date; a session without a published time counts as noon UTC that day
func makeDate(_ date: String, _ time: String?) -> (date: Date, timeKnown: Bool)? {
    if let time {
        let zoned = time.hasSuffix("Z") ? time : time + "Z"
        if let known = isoDate("\(date)T\(zoned)") { return (known, true) }
    }
    if let noon = isoDate("\(date)T12:00:00Z") { return (noon, false) }
    return nil
}

extension Race {
    var sessions: [Session] {
        var list: [Session] = []
        func add(_ name: String, _ slot: Slot?, _ minutes: Double) {
            guard let slot, let start = makeDate(slot.date, slot.time) else { return }
            list.append(Session(name: name, start: start.date, timeKnown: start.timeKnown, minutes: minutes))
        }
        add("FP1", fp1, 60)
        add("FP2", fp2, 60)
        add("FP3", fp3, 60)
        add("Sprint Quali", sprintQualifying, 45)
        add("Sprint", sprint, 60)
        add("Quali", qualifying, 60)
        add("Race", Slot(date: date, time: time), 120)
        return list.sorted { $0.start < $1.start }
    }

    var startsAt: Date { makeDate(date, time)?.date ?? .distantPast }

    /// A round counts as finished 3 hours after the race starts; then the next round takes over
    var finishedBy: Date { startsAt.addingTimeInterval(3 * 3600) }

    var isSprintWeekend: Bool { sprint != nil }

    /// "2027-1"
    var key: String { "\(season)-\(round)" }

    /// "Bahrain Grand Prix in Malaysia" → ("Bahrain", "Grand Prix in Malaysia")
    var titleParts: (name: String, rest: String) {
        guard let range = raceName.range(of: " Grand Prix") else { return (raceName, "") }
        return (String(raceName[..<range.lowerBound]), String(raceName[range.lowerBound...].dropFirst()))
    }
}

/// Where a round stands at a given moment
enum RoundStage: Equatable {
    /// Counting down to this session
    case upcoming(Int)
    case live(Int)
    case finished
}

extension Race {
    func stage(at now: Date) -> RoundStage {
        let sessions = sessions
        if let live = sessions.firstIndex(where: { $0.start <= now && now < $0.end && $0.timeKnown }) { return .live(live) }
        if let next = sessions.firstIndex(where: { $0.start > now }) { return .upcoming(next) }
        return .finished
    }

    /// How many of the five start lights are on: one more each day of race week, all five on race day
    func startLights(at now: Date, calendar: Calendar = .current) -> Int {
        guard finishedBy > now else { return 0 }
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now),
                                           to: calendar.startOfDay(for: startsAt)).day ?? 99
        return min(max(5 - days, 0), 5)
    }
}

/// The first Grand Prix that hasn't finished = the current round (race weekend under way) or the next one
func pick(_ seasons: [Season], now: Date = Date()) -> (current: (race: Race, total: Int)?, previous: Race?) {
    var previous: Race?
    for season in seasons.sorted(by: { $0.year < $1.year }) {
        for race in season.races {
            if race.finishedBy > now {
                return (current: (race: race, total: season.races.count), previous: previous)
            }
            previous = race
        }
    }
    return (current: nil, previous: previous)
}

// MARK: - Text

/// Days, hours, minutes and seconds until a moment
struct Remaining: Equatable {
    let days, hours, minutes, seconds: Int

    init(until date: Date, now: Date) {
        let left = max(Int(date.timeIntervalSince(now).rounded(.up)), 0)
        days = left / 86400
        hours = left % 86400 / 3600
        minutes = left % 3600 / 60
        seconds = left % 60
    }
}

/// e.g. "2d 3h", "5h 20m", "12m"
func countdown(_ interval: TimeInterval) -> String {
    let m = Int(interval / 60)
    if m < 1 { return "<1m" }
    let d = m / 1440, h = m % 1440 / 60, mm = m % 60
    if d > 0 { return "\(d)d \(h)h" }
    if h > 0 { return "\(h)h \(mm)m" }
    return "\(mm)m"
}

/// "Qatar Grand Prix" → "Qatar GP"
func short(_ raceName: String) -> String {
    raceName.replacingOccurrences(of: "Grand Prix", with: "GP")
}

/// 84.567 → "1:24.567"
func lapText(_ seconds: Double) -> String {
    let milliseconds = Int((seconds * 1000).rounded())
    let minutes = milliseconds / 60000
    let rest = Double(milliseconds % 60000) / 1000
    return minutes > 0 ? String(format: "%d:%06.3f", minutes, rest) : String(format: "%.3f", rest)
}

/// Total race time: 5504.742 → "1:31:44.742", 1844.2 → "30:44.200"
func raceTime(_ seconds: Double) -> String {
    let milliseconds = Int((seconds * 1000).rounded())
    let hours = milliseconds / 3_600_000
    let minutes = milliseconds % 3_600_000 / 60000
    let rest = Double(milliseconds % 60000) / 1000
    return hours > 0 ? String(format: "%d:%02d:%06.3f", hours, minutes, rest)
                     : String(format: "%d:%06.3f", minutes, rest)
}

/// Sprint / race result like the official classification: the winner's time, then "+5.123s", "+1 Lap", "DNF"
func raceGap(_ result: OFResult, winner: Bool) -> String {
    if result.dsq == true { return "DSQ" }
    if result.dns == true { return "DNS" }
    if result.dnf == true { return "DNF" }
    if winner { return result.duration?.seconds.map(raceTime) ?? "—" }
    switch result.gapToLeader {
    case .seconds(let gap)?:
        return String(format: "+%.3fs", gap)
    case .text(let text)?:
        return text.replacingOccurrences(of: "LAPS", with: "Laps").replacingOccurrences(of: "LAP", with: "Lap")
    default:
        return "—"
    }
}

/// "Practice 1" → "FP1", "Qualifying" → "Quali" …
func shortSession(_ name: String) -> String {
    switch name {
    case "Practice 1": return "FP1"
    case "Practice 2": return "FP2"
    case "Practice 3": return "FP3"
    case "Qualifying": return "Quali"
    case "Sprint Qualifying", "Sprint Shootout": return "Sprint Quali"
    default: return name
    }
}

/// "Alpine F1 Team" → "Alpine", "RB F1 Team" → "Racing Bulls"
func teamName(_ constructor: StandingConstructor) -> String {
    if constructor.constructorId == "rb" { return "Racing Bulls" }
    return constructor.name.replacingOccurrences(of: " F1 Team", with: "")
}

/// "Lando Norris" → "NOR", for when Jolpica has no code
func fallbackCode(_ name: String) -> String {
    String(name.split(separator: " ").last?.prefix(3) ?? "").uppercased()
}

/// "São Paulo Grand Prix" → "sao-paulo-grand-prix" (formula1.com URL style)
func urlSlug(_ s: String) -> String {
    s.folding(options: .diacriticInsensitive, locale: nil)
        .lowercased()
        .replacingOccurrences(of: " ", with: "-")
        .filter { $0.isLetter || $0.isNumber || $0 == "-" }
}

// MARK: - Championship maths

/// Most points one driver / one team can still score: every race and sprint that is still to come or not yet
/// counted in the standings (current rules: race 25 / 18, sprint 8 / 7, no fastest-lap point)
func pointsStillAvailable(races: [Race], standingsRound: Int, now: Date = Date()) -> (driver: Double, team: Double) {
    var driver = 0.0, team = 0.0
    for race in races {
        let pending = (Int(race.round) ?? 0) > standingsRound
        if pending || race.finishedBy > now {
            driver += 25
            team += 25 + 18
        }
        if let sprint = race.sprint, let start = makeDate(sprint.date, sprint.time)?.date,
           pending || start.addingTimeInterval(2 * 3600) > now {
            driver += 8
            team += 8 + 7
        }
    }
    return (driver, team)
}

/// 1-based positions that can no longer change: both the gap to the one ahead and the gap to the one behind
/// are bigger than what is still available (equal points could still go either way on countback)
func lockedPositions(_ points: [Double], available: Double) -> Set<Int> {
    if available <= 0 { return Set(points.indices.map { $0 + 1 }) }
    var locked = Set<Int>()
    for i in points.indices {
        let safeAhead = i == 0 || points[i - 1] - points[i] > available
        let safeBehind = i == points.count - 1 || points[i] - points[i + 1] > available
        if safeAhead && safeBehind { locked.insert(i + 1) }
    }
    return locked
}
