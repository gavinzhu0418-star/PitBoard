import AppKit
import Observation

/// One Grand Prix of the loaded calendars
struct Round: Identifiable, Equatable {
    let race: Race
    let number: Int
    let total: Int
    var id: String { race.key }

    var title: String { "\(race.season) · Round \(number) of \(total)" }
}

/// Everything the panel shows, and the only one that goes online for it: when PitBoard starts, when the panel opens
/// and the data is older than ten minutes, and for a round somebody looks at. Never by itself while the panel is closed.
@MainActor
@Observable
final class Paddock {
    /// Every round of the loaded seasons, oldest first
    private(set) var rounds: [Round] = []
    /// The Grand Prix under way or, between two of them, the next one; nil after the last one of the calendar
    private(set) var current: Int?
    /// The round on the screen
    private(set) var selected = 0

    private(set) var standings: Standings?
    private(set) var board: SessionBoard?
    /// Year → driver code → team colour (hex). By year, because drivers change teams.
    private(set) var driverPaints: [Int: [String: String]] = [:]
    private(set) var winners: [String: Winner] = [:]
    private(set) var extras: [String: RaceExtras] = [:]
    private(set) var maps: [String: CircuitMap] = [:]
    private(set) var poleLaps: [String: PoleLap] = [:]
    private(set) var logoShelf = LogoShelf()
    /// Formula 1's own, for the menu bar
    private(set) var seriesLogo = LogoFiles.cachedSeries()

    private(set) var fetchedAt: Date?
    private(set) var isSyncing = false
    private(set) var syncError: String?
    private(set) var boardError: String?
    private(set) var mapErrors: [String: String] = [:]
    /// The round whose details are on their way, or about to be asked for
    private(set) var loading: String?

    /// Goes up whenever the rounds or the selected one change by themselves, not because somebody chose another
    @ObservationIgnored private(set) var revision = 0
    @ObservationIgnored private(set) var seasons: [Season] = []
    @ObservationIgnored private var details: Task<Void, Never>?
    /// Circuits (and years) whose pole lap was looked for since PitBoard started
    @ObservationIgnored private var searchedLaps: Set<String> = []
    /// Teams formula1.com has no logo of
    @ObservationIgnored private var missingLogos: Set<TeamLogo> = []
    @ObservationIgnored private var isLoadingLogos = false

    /// How long somebody has to stay on a round before its details are fetched
    private static let dwell: Duration = .milliseconds(600)
    private static let staleAfter: TimeInterval = 600

    init(cache: Cache? = Store.load(), now: Date = Date()) {
        guard let cache else { return }
        fetchedAt = cache.fetchedAt
        standings = cache.standings
        board = cache.board
        driverPaints = cache.paints ?? [:]
        extras = cache.extras ?? [:]
        winners = cache.winners ?? [:]
        adopt(cache.seasons, now: now)
        Task { await loadLogos(isOnline: false) }
    }

    var round: Round? { rounds.indices.contains(selected) ? rounds[selected] : nil }

    /// The round the menu bar shows: the current one or, once the calendar is over, the last one
    var home: Int? { current ?? (rounds.isEmpty ? nil : rounds.count - 1) }

    func winner(of round: Round) -> Winner? { winners[round.id] }

    // MARK: - What the cards show

    var standingsTable: StandingsTable? {
        standings.map { makeStandings($0, seasons: seasons, driverPaints: standingsPaints) }
    }

    var resultTable: ResultTable? {
        var names: [String: String] = [:]
        for entry in standings?.drivers ?? [] {
            if let code = entry.driver.code { names[code] = entry.driver.familyName }
        }
        return board.map { makeResult($0, seasons: seasons, names: names) }
    }

    var strategyTable: StrategyTable { makeStrategy(round.flatMap { extras[$0.id] }) }

    var circuitTable: CircuitTable? {
        round.map { makeCircuit($0.race, extras: extras[$0.id], teamPaints: teamPaints(standings, driverPaints: standingsPaints)) }
    }

    /// The colours of the season the standings are from, or the latest ones
    private var standingsPaints: [String: String] {
        driverPaints[standings?.season ?? 0] ?? driverPaints.max { $0.key < $1.key }?.value ?? [:]
    }

    // MARK: - Choosing a round

    func select(_ index: Int) {
        guard rounds.indices.contains(index), index != selected else { return }
        selected = index
        loadDetails(after: Self.dwell)
    }

    /// Time went by: maybe another round is the current one now.
    func catchUp(now: Date = Date()) {
        let index = currentIndex(at: now)
        guard index != current else { return }
        let wasHome = selected == home
        current = index
        if wasHome { selected = home ?? 0 }
        revision += 1
    }

    private func currentIndex(at now: Date) -> Int? {
        guard let key = pick(seasons, now: now).current?.race.key else { return nil }
        return rounds.firstIndex { $0.id == key }
    }

    private func adopt(_ seasons: [Season], now: Date) {
        let shown = round?.id
        let wasHome = shown == nil || selected == home
        self.seasons = seasons.sorted { $0.year < $1.year }
        let fresh = self.seasons.flatMap { season in
            season.races.map { Round(race: $0, number: Int($0.round) ?? 0, total: season.races.count) }
        }
        guard fresh != rounds || currentIndex(at: now) != current else { return }
        rounds = fresh
        current = currentIndex(at: now)
        let stay = wasHome ? nil : rounds.firstIndex { $0.id == shown }
        selected = stay ?? home ?? 0
        revision += 1
    }

    // MARK: - Going online

    /// The panel opens: back to the current round, and online for whatever is missing or old.
    func refreshIfNeeded(now: Date = Date()) {
        catchUp(now: now)
        if let home, home != selected { selected = home }
        loadDetails()
        if let fetchedAt, now.timeIntervalSince(fetchedAt) < Self.staleAfter, syncError == nil {
            Task {
                await loadSeriesLogo()
                await loadLogos(isOnline: true)
            }
            return
        }
        sync()
    }

    func sync() {
        guard !isSyncing else { return }
        isSyncing = true
        Task { await loadSeriesLogo() }
        Task {
            await syncAll(now: Date())
            isSyncing = false
            if loading != round?.id { loadDetails() }
        }
    }

    private func syncAll(now: Date) async {
        do {
            adopt(try await Calendars.sync(now: now), now: now)
            fetchedAt = now
            syncError = nil
        } catch {
            syncError = reason(for: error)
            return
        }
        save()
        // The rest is extra: whatever fails keeps its last copy
        async let standings: Void = syncStandings(now: now)
        async let winners: Void = syncWinners(now: now)
        async let board: Void = syncBoard(now: now)
        _ = await (standings, winners, board)
        save()
        await loadLogos(isOnline: true)
    }

    private func syncStandings(now: Date) async {
        let year = Calendar(identifier: .gregorian).component(.year, from: now)
        if let fresh = try? await Jolpica.standings(year: year), fresh != standings { standings = fresh }
    }

    private func syncWinners(now: Date) async {
        for season in seasons {
            let finished = season.races.filter { $0.finishedBy <= now }
            guard finished.contains(where: { winners[$0.key] == nil }),
                  let fresh = try? await Jolpica.winners(year: season.year) else { continue }
            winners.merge(fresh) { $1 }
        }
    }

    private func syncBoard(now: Date) async {
        do {
            let latest = try await OpenF1.latestBoard(now: now)
            if latest.board != board { board = latest.board }
            let year = latest.board.year ?? Calendar(identifier: .gregorian).component(.year, from: now)
            driverPaints[year, default: [:]].merge(latest.colours) { $1 }
            boardError = nil
        } catch {
            boardError = reason(for: error)
        }
    }

    // MARK: - Logos

    /// It is all there is to see of PitBoard, so it doesn't wait for the rest.
    private func loadSeriesLogo() async {
        guard seriesLogo == nil else { return }
        seriesLogo = try? await LogoFiles.loadSeries()
    }

    /// Of every team in the standings, in the latest session, and with a winner
    private var wantedLogos: Set<TeamLogo> {
        var wanted: Set<TeamLogo> = []
        if let table = standingsTable { wanted.formUnion((table.drivers + table.teams).compactMap(\.logo)) }
        if let table = resultTable { wanted.formUnion(table.rows.compactMap(\.logo)) }
        for round in rounds { if let logo = logo(ofWinnerOf: round) { wanted.insert(logo) } }
        return wanted
    }

    func logo(ofWinnerOf round: Round) -> TeamLogo? {
        guard let winner = winner(of: round), let year = Int(round.race.season) else { return nil }
        return TeamLogo(constructorId: winner.constructorId, year: year)
    }

    /// - Parameter isOnline: whether those that aren't in the cache may be downloaded
    private func loadLogos(isOnline: Bool) async {
        let missing = wantedLogos.subtracting(logoShelf.logos.keys).subtracting(missingLogos)
        guard !missing.isEmpty, !isLoadingLogos else { return }
        isLoadingLogos = true
        defer { isLoadingLogos = false }
        var loaded = logoShelf
        await withTaskGroup(of: LogoAnswer.self) { group in
            for logo in missing {
                group.addTask {
                    guard isOnline else { return LogoAnswer(logo: logo, looks: LogoFiles.cached(logo), isFinal: false) }
                    do {
                        return LogoAnswer(logo: logo, looks: try await LogoFiles.load(logo), isFinal: true)
                    } catch {
                        return LogoAnswer(logo: logo, looks: nil, isFinal: false)
                    }
                }
            }
            for await answer in group {
                if let looks = answer.looks { loaded.logos[answer.logo] = looks } else if answer.isFinal { missingLogos.insert(answer.logo) }
            }
        }
        // All at once, so that they don't trickle in one by one
        if loaded != logoShelf { logoShelf = loaded }
    }

    // MARK: - Details of the round on the screen

    func loadDetails(after dwell: Duration = .zero) {
        details?.cancel()
        loading = round?.id
        guard let race = round?.race else { return }
        details = Task {
            if dwell > .zero {
                try? await Task.sleep(for: dwell)
                guard !Task.isCancelled else { return }
            }
            async let page: Void = loadPage(race)
            async let telemetry: Void = loadTelemetry(race)
            async let weather: Void = loadWeather(race)
            _ = await (page, telemetry, weather)
            save()
            guard !Task.isCancelled else { return }
            loading = nil
        }
    }

    private func change(_ race: Race, with change: RaceInfo.Change?) {
        guard let change else { return }
        change(&extras[race.key, default: RaceExtras()])
    }

    /// From formula1.com: circuit facts, tyres and the official map
    private func loadPage(_ race: Race) async {
        let key = race.key
        change(race, with: await RaceInfo.web(race, known: extras[key], now: Date()))
        change(race, with: await RaceInfo.record(race, known: extras[key]))
        guard maps[key] == nil else { return }
        do {
            let map = try await TrackMap.load(race)
            // They are large, and quickly read from the disk again.
            if maps.count >= 6 { maps = maps.filter { $0.key == home.map { rounds[$0].id } } }
            maps[key] = map
            mapErrors[key] = nil
        } catch is CancellationError {
        } catch let error as URLError where error.code == .cancelled {
        } catch {
            mapErrors[key] = reason(for: error)
        }
    }

    private func loadWeather(_ race: Race) async {
        change(race, with: await RaceInfo.weather(race, known: extras[race.key], now: Date()))
    }

    /// From OpenF1: the pole lap for the car, and what the top three did in the last race here
    private func loadTelemetry(_ race: Race) async {
        await loadPoleLap(race)
        change(race, with: await RaceInfo.past(race, known: extras[race.key], now: Date()))
    }

    // MARK: - Pole laps

    /// What is known about a circuit without going online
    func poleLap(on circuitId: String?) -> PoleLap? {
        guard let circuitId else { return nil }
        return poleLaps[circuitId]
    }

    /// Reads the laps of a round and the ones next to it from the disk
    func preparePoleLaps(around round: Int) {
        for index in (round - 1)...(round + 1) where rounds.indices.contains(index) {
            guard let id = rounds[index].race.circuit.circuitId, poleLaps[id] == nil,
                  let lap = Store.poleLap(id) else { continue }
            poleLaps[id] = lap
        }
    }

    private func loadPoleLap(_ race: Race) async {
        guard let circuit = Circuits.named(race.circuit.circuitId) else { return }
        if poleLaps[circuit.id] == nil { poleLaps[circuit.id] = Store.poleLap(circuit.id) }
        let known = poleLaps[circuit.id]
        // There is a newer one as soon as a later qualifying on this circuit is over
        let latest = seasons.filter { season in
            season.races.contains { $0.circuit.circuitId == circuit.id && $0.finishedBy <= Date() }
        }.map(\.year).max()
        // Laps from before version 2.1 have no pedals
        let isComplete = known.map { $0.corners != nil && $0.trace.throttle != nil } ?? false
        if let known, isComplete, known.year >= latest ?? 0 { return }
        let search = "\(circuit.id) \(latest ?? 0)"
        guard !searchedLaps.contains(search) else { return }

        do {
            let isCurrent = known.map { $0.year >= latest ?? 0 && $0.trace.throttle != nil } ?? false
            guard var lap = isCurrent ? known : try await OpenF1.poleLap(on: circuit) ?? known else {
                searchedLaps.insert(search)
                return
            }
            if lap.corners == nil {
                let corners = known?.year == lap.year ? known?.corners : nil
                lap.corners = if let corners { corners } else { try? await Corners.load(circuit, year: lap.year) }
            }
            searchedLaps.insert(search)
            guard lap != known else { return }
            poleLaps[circuit.id] = lap
            Store.save(lap)
        } catch {
            // Tried again the next time somebody looks at this circuit
        }
    }

    // MARK: - Cache

    private func save() {
        guard let fetchedAt else { return }
        Store.save(Cache(fetchedAt: fetchedAt, seasons: seasons, standings: standings, board: board,
                         extras: extras, winners: winners, paints: driverPaints))
    }
}

private struct LogoAnswer {
    let logo: TeamLogo
    let looks: [TeamLogo.Look: LogoPicture]?
    /// Whether there is no point in asking again
    let isFinal: Bool
}

/// Runs `read` now, and again after anything it read has changed.
@MainActor
func follow(_ read: @escaping @MainActor () -> Void) {
    withObservationTracking(read) {
        Task { @MainActor in follow(read) }
    }
}
