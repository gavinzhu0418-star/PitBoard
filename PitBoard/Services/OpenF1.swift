import Foundation

/// The free tier allows 3 requests a second and 30 a minute. Everybody waits here for their turn.
private actor Turnstile {
    private var passed: [Date] = []

    func pass() async throws {
        while true {
            let now = Date()
            passed.removeAll { now.timeIntervalSince($0) >= 60 }
            let sinceLast = passed.last.map { now.timeIntervalSince($0) } ?? 1
            let wait: TimeInterval
            if passed.count >= 28, let first = passed.first {
                wait = 60.1 - now.timeIntervalSince(first)
            } else if sinceLast < 0.36 {
                wait = 0.36 - sinceLast
            } else {
                passed.append(now)
                return
            }
            try await Task.sleep(nanoseconds: UInt64(max(wait, 0.02) * 1e9))
        }
    }
}

/// The list of a year's sessions is needed for several things; one request does for all of them.
private actor SessionLists {
    private var lists: [Int: (at: Date, sessions: [OFSession])] = [:]

    func sessions(_ year: Int) async throws -> [OFSession] {
        // Seasons that are over don't change any more
        let isOver = year < Calendar(identifier: .gregorian).component(.year, from: Date())
        if let known = lists[year], isOver || Date().timeIntervalSince(known.at) < 600 { return known.sessions }
        let sessions = try await OpenF1.fetch([OFSession].self, "sessions?year=\(year)")
        lists[year] = (Date(), sessions)
        return sessions
    }
}

enum OpenF1 {
    private static let base = "https://api.openf1.org/v1/"
    private static let turnstile = Turnstile()
    private static let lists = SessionLists()

    fileprivate static func fetch<T: Decodable>(_ type: T.Type, _ path: String) async throws -> T {
        for pause in [4.0, 15.0] {
            try await turnstile.pass()
            do {
                return try await API.get(type, base + path, snakeCase: true)
            } catch let error as HTTPStatusError where error.code == 429 {
                try await Task.sleep(nanoseconds: UInt64(pause * 1e9))
            }
        }
        try await turnstile.pass()
        return try await API.get(type, base + path, snakeCase: true)
    }

    /// Finished sessions of a year, oldest first. OpenF1 treats a session as live, and paid, until half an hour after
    /// its end.
    private static func finished(_ year: Int, now: Date) async throws -> [OFSession] {
        try await lists.sessions(year).filter { session in
            guard session.isCancelled != true, let end = session.dateEnd.flatMap(isoDate) else { return false }
            return end.addingTimeInterval(30 * 60) <= now
        }.sorted { ($0.dateEnd ?? "") < ($1.dateEnd ?? "") }
    }

    // MARK: Calendar

    /// A season put together from OpenF1's meetings and sessions, in the form Jolpica uses
    static func season(_ year: Int) async throws -> Season {
        let meetings = try await fetch([OFMeeting].self, "meetings?year=\(year)")
        return buildSeason(year: year, meetings: meetings, sessions: try await lists.sessions(year))
    }

    // MARK: Latest session

    /// The most recent finished session. Practice is ordered by best lap; qualifying, sprint and race by
    /// classification. Also returns every driver's team colour (driver code → hex).
    static func latestBoard(now: Date = Date()) async throws -> (board: SessionBoard, colours: [String: String]) {
        let year = Calendar(identifier: .gregorian).component(.year, from: now)
        var latest: OFSession?
        for season in [year, year - 1] where latest == nil {
            latest = try await finished(season, now: now).last
        }
        guard let session = latest else { throw AppError(message: "no finished session yet") }

        let key = session.sessionKey
        let drivers = try await fetch([OFDriver].self, "drivers?session_key=\(key)")
        let results = try await fetch([OFResult].self, "session_result?session_key=\(key)")
        let isRace = session.sessionName == "Race" || session.sessionName == "Sprint"
        // For a sprint or race the best laps come from the laps; practice and qualifying have them in the results
        let laps = isRace ? try await fetch([OFLap].self, "laps?session_key=\(key)") : []
        return buildBoard(session: session, drivers: drivers, results: results, laps: laps)
    }

    // MARK: Last race here

    /// The most recent race on this circuit up to a season (OpenF1 covers 2023 onwards): the top three with their
    /// stints. nil when there is none.
    static func pastStrategy(for race: Race, upTo season: Int, now: Date = Date()) async throws -> PastStrategy? {
        guard season >= 2023 else { return nil }
        for year in stride(from: season, through: 2023, by: -1) {
            guard let session = try await finished(year, now: now)
                .last(where: { $0.sessionName == "Race" && race.isAtCircuit(of: $0) }) else { continue }
            let key = session.sessionKey
            let results = try await fetch([OFResult].self, "session_result?session_key=\(key)")
            let drivers = try await fetch([OFDriver].self, "drivers?session_key=\(key)")
            let stints = try await fetch([OFStint].self, "stints?session_key=\(key)")
            return buildPastStrategy(place: session.location ?? session.circuitShortName ?? race.circuit.circuitName,
                                     year: year, results: results, drivers: drivers, stints: stints)
        }
        return nil
    }

    // MARK: Pole lap

    /// The pole lap of the most recent qualifying on a circuit, laid onto its outline. nil when there is none, or when
    /// the circuit has changed since.
    static func poleLap(on circuit: CircuitInfo, now: Date = Date()) async throws -> PoleLap? {
        let year = Calendar(identifier: .gregorian).component(.year, from: now)
        for season in stride(from: year, through: 2023, by: -1) {
            guard let session = try await finished(season, now: now)
                .last(where: { $0.sessionName == "Qualifying" && $0.circuitKey == circuit.openF1Key }) else { continue }
            let key = session.sessionKey
            let results = try await fetch([OFResult].self, "session_result?session_key=\(key)&position=1")
            guard let first = results.first, let lapTime = first.duration?.seconds else { continue }
            let number = first.driverNumber
            let laps = try await fetch([OFLap].self, "laps?session_key=\(key)&driver_number=\(number)")
            guard let lap = laps.last(where: { abs(($0.lapDuration ?? 0) - lapTime) < 0.0015 }),
                  let start = lap.dateStart.flatMap(isoDate) else { continue }

            let window = "session_key=\(key)&driver_number=\(number)"
                + "&date%3E=\(stamp(start.addingTimeInterval(-0.6)))&date%3C=\(stamp(start.addingTimeInterval(lapTime + 0.6)))"
            let places = try await fetch([OFLocation].self, "location?\(window)")
            let readings = try await fetch([OFCarData].self, "car_data?\(window)")
            let driver = try await fetch([OFDriver].self, "drivers?session_key=\(key)&driver_number=\(number)").first
            guard let trace = buildTrace(start: start, lapTime: lapTime, places: places, readings: readings,
                                         outline: circuit.outline) else { return nil }
            return PoleLap(circuitId: circuit.id, year: season, code: driver?.nameAcronym ?? "#\(number)",
                           name: driver?.lastName, colour: driver?.teamColour, trace: trace, corners: nil)
        }
        return nil
    }

    /// "2025-04-12T17:08:36.387"
    private static func stamp(_ date: Date) -> String {
        let milliseconds = Int((date.timeIntervalSince1970 * 1000).rounded())
        let whole = Date(timeIntervalSince1970: Double(milliseconds / 1000)).formatted(.iso8601)
        return whole.replacingOccurrences(of: "Z", with: String(format: ".%03d", milliseconds % 1000))
    }
}

// MARK: - Turning answers into something to show

extension OpenF1 {
    static func buildSeason(year: Int, meetings: [OFMeeting], sessions: [OFSession]) -> Season {
        let byMeeting = Dictionary(grouping: sessions.filter { $0.isCancelled != true }) { $0.meetingKey ?? -1 }
        let weekends = meetings
            .filter { $0.isCancelled != true && !$0.meetingName.localizedCaseInsensitiveContains("testing") }
            .sorted { ($0.dateStart ?? "") < ($1.dateStart ?? "") }
            .compactMap { meeting -> (OFMeeting, [String: Slot])? in
                var slots: [String: Slot] = [:]
                for session in byMeeting[meeting.meetingKey] ?? [] {
                    guard let start = session.dateStart, start.count >= 19 else { continue }
                    slots[session.sessionName] = slot(start)
                }
                return slots["Race"] == nil ? nil : (meeting, slots)
            }
        let races = weekends.enumerated().map { index, weekend in
            let (meeting, slots) = weekend
            let circuit = Circuits.withOpenF1Key(meeting.circuitKey)?.asCircuit ?? Circuit(
                circuitId: nil, circuitName: meeting.circuitShortName ?? meeting.location ?? meeting.meetingName,
                location: Location(locality: meeting.location, country: meeting.countryName, lat: nil, long: nil))
            return Race(season: "\(year)", round: "\(index + 1)", raceName: meeting.meetingName, circuit: circuit,
                        date: slots["Race"]!.date, time: slots["Race"]!.time,
                        fp1: slots["Practice 1"], fp2: slots["Practice 2"], fp3: slots["Practice 3"],
                        sprintQualifying: slots["Sprint Qualifying"] ?? slots["Sprint Shootout"],
                        sprint: slots["Sprint"], qualifying: slots["Qualifying"])
        }
        return Season(year: year, races: races)
    }

    /// "2027-03-14T15:00:00+00:00" → 2027-03-14, 15:00:00Z
    private static func slot(_ start: String) -> Slot {
        guard let date = isoDate(start) else { return Slot(date: String(start.prefix(10)), time: nil) }
        let text = date.formatted(.iso8601)   // always in UTC: 2027-03-14T15:00:00Z
        return Slot(date: String(text.prefix(10)), time: String(text.dropFirst(11)))
    }

    static func buildBoard(session: OFSession, drivers: [OFDriver], results: [OFResult], laps: [OFLap])
        -> (board: SessionBoard, colours: [String: String]) {
        var info: [Int: OFDriver] = [:]
        var colours: [String: String] = [:]
        for driver in drivers {
            info[driver.driverNumber] = driver
            if let code = driver.nameAcronym, let hex = driver.teamColour { colours[code] = hex }
        }

        let name = session.sessionName
        let isPractice = name.hasPrefix("Practice") || name.hasPrefix("Day")
        let isRace = name == "Race" || name == "Sprint"
        var best: [Int: Double] = [:]
        if isRace {
            for lap in laps {
                guard let time = lap.lapDuration, time > 0 else { continue }
                best[lap.driverNumber] = min(best[lap.driverNumber] ?? time, time)
            }
        } else {
            for result in results {
                if let time = result.duration?.seconds { best[result.driverNumber] = time }
            }
        }

        // Everyone: practice fastest first (no lap time at the end); otherwise classification order
        // (no position at the end); ties by car number so the order stays put between refreshes
        let ordered = results.sorted { a, b in
            let keyA = isPractice ? (best[a.driverNumber] ?? .infinity) : Double(a.position ?? Int.max)
            let keyB = isPractice ? (best[b.driverNumber] ?? .infinity) : Double(b.position ?? Int.max)
            return keyA != keyB ? keyA < keyB : a.driverNumber < b.driverNumber
        }

        func row(_ number: Int, position: Int, time: String, fastest: Bool) -> BoardRow {
            let code = info[number]?.nameAcronym ?? "#\(number)"
            return BoardRow(position: position, code: code, name: info[number]?.lastName, colour: colours[code],
                            time: time, fastest: fastest, team: info[number]?.teamName)
        }
        let fastest = best.values.min()
        let rows = ordered.enumerated().map { index, result in
            let time = best[result.driverNumber]
            // Sprint / race: winner's time, then the gap to the winner; practice / qualifying: best lap
            return row(result.driverNumber, position: isPractice ? index + 1 : (result.position ?? 0),
                       time: isRace ? raceGap(result, winner: index == 0) : (time.map(lapText) ?? "—"),
                       fastest: !isRace && time != nil && time == fastest)
        }
        let place = session.location ?? session.countryName ?? ""
        var board = SessionBoard(title: "\(place) · \(shortSession(name))", rows: rows)
        board.circuitKey = session.circuitKey
        board.year = session.year
        board.session = shortSession(name)
        // Sprint / race: whoever set the fastest lap gets a line of their own under the results
        if isRace, let quickest = best.min(by: { $0.value < $1.value }) {
            board.fastestLap = row(quickest.key, position: 0, time: lapText(quickest.value), fastest: true)
        }
        return (board, colours)
    }

    static func buildTrace(start: Date, lapTime: Double, places: [OFLocation], readings: [OFCarData],
                           outline: [Vector]) -> LapTrace? {
        LapTrace.measured(
            places: places.compactMap { place in
                guard let date = isoDate(place.date), let x = place.x, let y = place.y else { return nil }
                return LapTrace.Place(time: date.timeIntervalSince(start), x: x / 10, y: y / 10)
            },
            readings: readings.compactMap { reading in
                guard let date = isoDate(reading.date), let speed = reading.speed else { return nil }
                // Pedals beyond 100 % mark readings that got lost on the way
                let isValid = (reading.throttle ?? 0) <= 100 && (reading.brake ?? 0) <= 100
                return LapTrace.Reading(time: date.timeIntervalSince(start), speed: speed / 3.6, gear: reading.nGear ?? 0,
                                        throttle: reading.throttle.map { $0 / 100 }, brake: reading.brake.map { $0 / 100 },
                                        flap: reading.drs.map { $0 >= 10 }, isValid: isValid)
            },
            lapTime: lapTime, outline: outline)
    }
}

// MARK: - Corner numbers (MultiViewer, the source OpenF1 points to for circuits)

enum Corners {
    private struct Response: Decodable {
        struct Mark: Decodable {
            let number: Int
            let letter: String?
            let length: Double
        }
        let corners: [Mark]
        let x: [Double]
        let y: [Double]
    }

    static func load(_ circuit: CircuitInfo, year: Int) async throws -> [Corner] {
        let url = "https://api.multiviewer.app/api/v1/circuits/\(circuit.openF1Key)/\(year)"
        let response = try await API.get(Response.self, url)
        let lap = ClosedLine.length(zip(response.x, response.y).map { Vector($0, $1) })
        guard lap > 0 else { return [] }
        return response.corners.map {
            Corner(number: $0.number, letter: $0.letter, position: Lap.wrapped($0.length / lap))
        }.sorted { $0.position < $1.position }
    }
}
