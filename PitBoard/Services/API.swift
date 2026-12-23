import Foundation

struct AppError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

struct HTTPStatusError: LocalizedError {
    let code: Int
    var errorDescription: String? { "HTTP \(code)" }
}

/// Why something couldn't be downloaded, in a few words that can follow a colon
func reason(for error: Error) -> String {
    switch error {
    case let error as URLError:
        switch error.code {
        case .notConnectedToInternet, .networkConnectionLost, .dataNotAllowed: return "no internet connection"
        case .timedOut, .cannotConnectToHost, .cannotFindHost, .dnsLookupFailed: return "the server doesn't answer"
        default: return error.localizedDescription
        }
    case is DecodingError:
        return "the server sent something unexpected"
    default:
        return error.localizedDescription
    }
}

enum API {
    /// GET something; any answer but 200 is an error
    static func data(_ url: URL, timeout: TimeInterval = 20) async throws -> Data {
        var request = URLRequest(url: url)
        request.timeoutInterval = timeout
        let (data, response) = try await URLSession.shared.data(for: request)
        if let http = response as? HTTPURLResponse, http.statusCode != 200 {
            throw HTTPStatusError(code: http.statusCode)
        }
        return data
    }

    /// GET a JSON endpoint and decode it
    static func get<T: Decodable>(_ type: T.Type, _ address: String, snakeCase: Bool = false) async throws -> T {
        guard let url = URL(string: address) else { throw AppError(message: "bad URL") }
        let decoder = JSONDecoder()
        if snakeCase { decoder.keyDecodingStrategy = .convertFromSnakeCase }
        return try decoder.decode(T.self, from: try await data(url))
    }
}

// MARK: - Jolpica

enum Jolpica {
    static let base = "https://api.jolpi.ca/ergast/f1/"

    static func season(_ year: Int) async throws -> Season {
        Season(year: year, races: try await API.get(ScheduleResponse.self, base + "\(year).json?limit=100").races)
    }

    /// Driver and constructor standings; before a season's first race, falls back to the previous season
    static func standings(year: Int) async throws -> Standings {
        for season in [year, year - 1] {
            let drivers = try await API.get(StandingsResponse<DriverStanding>.self,
                                            base + "\(season)/driverstandings.json?limit=100")
            guard !drivers.items.isEmpty else { continue }
            let teams = try await API.get(StandingsResponse<TeamStanding>.self,
                                          base + "\(season)/constructorstandings.json?limit=100")
            return Standings(season: season, round: drivers.round, drivers: drivers.items, teams: teams.items)
        }
        throw AppError(message: "no standings yet")
    }

    /// Every winner of a season so far, by round
    static func winners(year: Int) async throws -> [String: Winner] {
        let response = try await API.get(ResultsResponse.self, base + "\(year)/results/1.json?limit=100")
        var winners: [String: Winner] = [:]
        for race in response.races {
            guard let first = race.results.first else { continue }
            winners["\(year)-\(race.round)"] = Winner(
                code: first.driver.code ?? fallbackCode(first.driver.familyName), name: first.driver.familyName,
                constructorId: first.constructor.constructorId, team: teamName(first.constructor))
        }
        return winners
    }

    /// The lap record holder's code and team that year (all races on this circuit that year)
    static func recordHolder(year: Int, circuitId: String, time: String) async throws -> RecordHolder? {
        let url = base + "\(year)/circuits/\(circuitId)/results.json?limit=100"
        return pickRecordHolder(try await API.get(ResultsResponse.self, url).results, time: time)
    }
}

// MARK: - The calendar

enum Calendars {
    /// This year's calendar. Before its first race also last year's, to look back on; once no race is left also next
    /// year's, so the season opener shows after the finale.
    static func sync(now: Date = Date()) async throws -> [Season] {
        let year = Calendar(identifier: .gregorian).component(.year, from: now)
        var this = (try? await Jolpica.season(year)) ?? Season(year: year, races: [])
        if this.races.isEmpty { this = try await OpenF1.season(year) }

        if !this.races.contains(where: { $0.finishedBy > now }) {
            guard let next = await season(year + 1) else { return [this] }
            return [this, next]
        }
        if !this.races.contains(where: { $0.finishedBy <= now }), let last = await season(year - 1) {
            return [last, this]
        }
        return [this]
    }

    /// Jolpica takes a while to add a new season. OpenF1 has it as soon as the FIA has published the session times.
    private static func season(_ year: Int) async -> Season? {
        if let season = try? await Jolpica.season(year), !season.races.isEmpty { return season }
        if let season = try? await OpenF1.season(year), !season.races.isEmpty { return season }
        return nil
    }
}

// MARK: - Weather

enum Weather {
    /// The forecast at the circuit for the race start, +1 h and +2 h; nil when those hours aren't covered yet
    static func forecast(lat: String, long: String, start: Date) async throws -> [WeatherPoint]? {
        let url = "https://api.open-meteo.com/v1/forecast?latitude=\(lat)&longitude=\(long)"
            + "&hourly=weather_code,is_day&timeformat=unixtime&forecast_days=16"
        let response = try await API.get(ForecastResponse.self, url, snakeCase: true)
        return pickRacePoints(times: response.hourly.time, codes: response.hourly.weatherCode,
                              isDay: response.hourly.isDay, start: start)
    }
}
