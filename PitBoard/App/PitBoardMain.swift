import AppKit

@main
struct PitBoardMain {
    @MainActor
    static func main() {
        // PitBoard --print: fetch everything once and write it to the terminal, without the menu bar
        if CommandLine.arguments.contains("--print") {
            Task {
                await Printout.run()
                exit(0)
            }
            dispatchMain()
        }

        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        // The unit tests run inside of the app, but need nothing of it.
        guard ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil else { return app.run() }
        let delegate = AppDelegate()
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }
}

/// What the panel would show, as text
@MainActor
private enum Printout {
    static func run() async {
        await printData()
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
        print("---- PitBoard \(version) with " + TeamCar.allCases.filter { CarPictures.of($0) != nil }.map(\.name).joined(separator: ", "))
        print("---- Launch at login: " + (LoginItem.isOn ? "on, \(LoginItem.copy ?? "?")" : LoginItem.isBlocked ? "off in System Settings" : "off"))
    }

    private static func printData() async {
        let now = Date()
        let seasons: [Season]
        do {
            seasons = try await Calendars.sync(now: now)
        } catch {
            return print("Calendar failed: \(error.localizedDescription)")
        }
        guard let race = pick(seasons, now: now).current?.race else { return print("No Grand Prix left in the calendar") }
        printRound(race, of: seasons.first { "\($0.year)" == race.season }?.races.count ?? 0, now: now)
        await printDetails(race, now: now)
        await printStandings(seasons, now: now)
        await printResult(seasons, now: now)
    }

    private static func printRound(_ race: Race, of total: Int, now: Date) {
        print("\(race.season) · Round \(race.round) of \(total) · \(race.raceName)")
        let place = [race.circuit.location?.locality, race.circuit.location?.country].compactMap { $0 }.joined(separator: ", ")
        print("\(race.circuit.circuitName) · \(place)")
        for session in race.sessions {
            let mark = session.end <= now ? "✓" : session.start <= now ? "●" : " "
            let time = session.timeKnown ? Formats.clock.string(from: session.start) : "TBC"
            print("\(mark) \(session.name)\t\(Formats.day.string(from: session.start))  \(time)")
        }
        if case .upcoming(let index) = race.stage(at: now) {
            print("\(race.sessions[index].name) in \(countdown(race.sessions[index].start.timeIntervalSince(now)))")
        }
    }

    private static func printDetails(_ race: Race, now: Date) async {
        do {
            print("Map: \(try await TrackMap.imageURL(for: race).absoluteString)")
        } catch {
            print("Map failed: \(error.localizedDescription)")
        }
        let extras = await RaceInfo.refresh(race, known: nil, now: now)
        print("---- Tyres: " + (extras.compounds.map { compoundLabels($0).joined(separator: " · ") } ?? "not announced yet"))
        if let limit = extras.lapLimit { print("At most \(limit) laps per set") }
        if let facts = extras.facts {
            print("Length \(facts.length ?? "?") · Laps \(facts.laps.map(String.init) ?? "?")")
            if let time = facts.recordTime {
                let holder = extras.record.map { "\($0.code) (\($0.constructorId))" } ?? facts.recordName ?? "?"
                print("Lap record \(time) \(holder) \(facts.recordYear.map(String.init) ?? "")")
            }
        }
        if let past = extras.past {
            print("---- \(past.place) \(past.year) · Top 3 (\(past.laps) laps)")
            for row in past.rows {
                let stints = row.stints.map { "\($0.compound.prefix(1))\($0.from)-\($0.to)" }.joined(separator: " ")
                print("\(row.position)\t\(row.code)\t\(stints)\t\(pitText(pitLaps(row.stints)))")
            }
        }
        if let points = extras.weather {
            print("Forecast: " + points.map { weatherWords(code: $0.code) }.joined(separator: " › "))
        }
        guard let circuit = Circuits.named(race.circuit.circuitId) else { return print("No outline of this circuit") }
        do {
            guard let lap = try await OpenF1.poleLap(on: circuit, now: now) else { return print("No pole lap on this circuit") }
            print("Pole \(lap.year): \(lap.code) \(lapText(lap.trace.lapTime)), top speed \(Int((lap.trace.speed.max() ?? 0) * 3.6)) km/h")
        } catch {
            print("Pole lap failed: \(error.localizedDescription)")
        }
    }

    private static func printStandings(_ seasons: [Season], now: Date) async {
        do {
            let standings = try await Jolpica.standings(year: Calendar(identifier: .gregorian).component(.year, from: now))
            let table = makeStandings(standings, seasons: seasons, driverPaints: [:], now: now)
            for (title, rows) in [("Constructors", table.teams), ("Drivers", table.drivers)] {
                print("---- \(title) \(table.title)")
                for row in rows { print("\(row.position)\t\(row.name)\t\(row.pointsText)") }
            }
        } catch {
            print("Standings failed: \(error.localizedDescription)")
        }
    }

    private static func printResult(_ seasons: [Season], now: Date) async {
        do {
            let table = makeResult(try await OpenF1.latestBoard(now: now).board, seasons: seasons, names: [:])
            print("---- \(table.title)")
            for row in table.rows + (table.fastestLap.map { [$0] } ?? []) {
                print("\(row.position)\t\(row.name)\t\(row.time)\(row.isFastest ? "  fastest" : "")")
            }
        } catch {
            print("Latest session failed: \(error.localizedDescription)")
        }
    }
}
