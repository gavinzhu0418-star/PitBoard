import Foundation

/// Finds out what is still missing about one round. Nothing here throws: a part that fails stays empty and is tried
/// again on a later sync.
enum RaceInfo {
    typealias Change = @Sendable (inout RaceExtras) -> Void

    /// All of it, one after the other
    static func refresh(_ race: Race, known: RaceExtras?, now: Date = Date()) async -> RaceExtras {
        var extras = known ?? RaceExtras()
        if let change = await web(race, known: known, now: now) { change(&extras) }
        if let change = await record(race, known: extras) { change(&extras) }
        if let change = await past(race, known: extras, now: now) { change(&extras) }
        if let change = await weather(race, known: extras, now: now) { change(&extras) }
        return extras
    }

    // MARK: Lap record, last race here, weather

    /// A request that fails is tried again on a later sync; an answer of "nothing there" (a record before 2004,
    /// a new circuit) counts as done.
    static func record(_ race: Race, known: RaceExtras?) async -> Change? {
        guard needsRecord(known) else { return nil }
        guard let time = known?.facts?.recordTime, let year = known?.facts?.recordYear,
              let circuitId = race.circuit.circuitId else { return { $0.recordDone = true } }
        guard let holder = try? await Jolpica.recordHolder(year: year, circuitId: circuitId, time: time) else { return nil }
        return { $0.record = holder; $0.recordDone = true }
    }

    static func past(_ race: Race, known: RaceExtras?, now: Date) async -> Change? {
        let season = latestSeason(before: race, now: now)
        guard needsPast(known, upTo: season) else { return nil }
        do {
            let past = try await OpenF1.pastStrategy(for: race, upTo: season, now: now)
            return { $0.past = past; $0.pastSeason = season }
        } catch {
            return nil
        }
    }

    /// Needs a known start time and the circuit's coordinates
    static func weather(_ race: Race, known: RaceExtras?, now: Date) async -> Change? {
        guard let start = makeDate(race.date, race.time), start.timeKnown,
              needsWeather(known, start: start.date, now: now),
              let lat = race.circuit.location?.lat, let long = race.circuit.location?.long else { return nil }
        do {
            let forecast = try await Weather.forecast(lat: lat, long: long, start: start.date)
            return { $0.weather = forecast; $0.weatherAt = now }
        } catch {
            return nil
        }
    }

    // MARK: formula1.com

    /// The news feed (only the latest 10 articles, so it's just a fallback for the race page's links)
    private static let feed = URL(string: "https://www.formula1.com/en/latest/all.xml")!

    /// The race page gives the circuit facts and, in race week, links to the tyre article and any lap-limit article;
    /// the news feed is the fallback for those links; the tyre article names the compounds.
    static func web(_ race: Race, known: RaceExtras?, now: Date) async -> Change? {
        let wantsTyres = wantsTyres(start: race.startsAt, now: now)
        guard needsWeb(known, wantsTyres: wantsTyres, now: now) else { return nil }

        let season = Int(race.season) ?? 0
        let key = raceKey(race.raceName)
        var reached = false   // any answer at all, so that being offline doesn't count as a check
        var facts: CircuitFacts?
        var tyreLink: URL?
        var limit: Int?
        for slug in TrackMap.pageSlugs(race) {
            guard let url = TrackMap.racePage(race, slug: slug) else { continue }
            let html: String
            do {
                html = try await Pages.text(url)
                reached = true
            } catch is HTTPStatusError {
                reached = true   // the server answered (e.g. 404 for this slug): try the next one
                continue
            } catch {
                continue
            }
            guard let found = parseCircuitFacts(plainText(html)) else { continue }
            facts = found
            tyreLink = tyreArticleURL(in: html, season: season, raceKey: key)
            limit = lapLimitFromLinks(in: html, raceKey: key)
            break
        }

        var compounds: [Int]?
        if wantsTyres, known?.compounds == nil {
            if tyreLink == nil || limit == nil, let rss = try? await Pages.text(feed) {
                reached = true
                tyreLink = tyreLink ?? tyreArticleURL(in: rss, season: season, raceKey: key)
                limit = limit ?? lapLimitFromLinks(in: rss, raceKey: key)
            }
            if let tyreLink, let html = try? await Pages.text(tyreLink) {
                let text = plainText(html)
                compounds = parseCompounds(text)
                limit = limit ?? parseLapLimit(text)
            }
        }
        return { [facts, compounds, limit, reached] extras in
            if let facts { extras.facts = facts }
            if let compounds { extras.compounds = compounds }
            if let limit { extras.lapLimit = limit }
            extras.webCheckedAt = nextWebCheck(previous: extras.webCheckedAt, now: now, reached: reached)
        }
    }
}

/// Web pages as text. The race page is needed twice, for the facts and for the map, so it is kept for a while.
enum Pages {
    private actor Shelf {
        private var pages: [URL: (at: Date, text: String)] = [:]

        func text(_ url: URL) -> String? {
            pages = pages.filter { Date().timeIntervalSince($0.value.at) < 300 }
            return pages[url]?.text
        }

        func keep(_ text: String, for url: URL) { pages[url] = (Date(), text) }
    }

    private static let shelf = Shelf()

    static func text(_ url: URL) async throws -> String {
        if let known = await shelf.text(url) { return known }
        let text = String(decoding: try await API.data(url), as: UTF8.self)
        await shelf.keep(text, for: url)
        return text
    }
}
