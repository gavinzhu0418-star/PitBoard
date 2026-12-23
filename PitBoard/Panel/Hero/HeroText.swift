import SwiftUI

/// Everything written on the picture: which round it is, how long until it begins, when its sessions are, and the numbers
/// of the lap that is being replayed. `HeroView` moves and fades it along with the circuit.
struct HeroText: View {
    let paddock: Paddock
    let state: HeroState

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.clear
            if paddock.rounds.indices.contains(state.shown) {
                let round = paddock.rounds[state.shown]
                RoundHeading(round: round)
                    .offset(x: HeroLayout.margin, y: 17)
                TimelineView(.periodic(from: Date(timeIntervalSince1970: Date().timeIntervalSince1970.rounded(.down)), by: 1)) { moment in
                    ZStack(alignment: .topLeading) {
                        Color.clear
                        if state.isPlaying {
                            PracticeText(state: state)
                                .offset(x: HeroLayout.margin, y: HeroLayout.largeLights.maxY + 4)
                                .transition(.opacity)
                        } else {
                            RoundStatus(round: round, winner: paddock.winner(of: round), logo: paddock.logo(ofWinnerOf: round), now: moment.date)
                                .offset(x: HeroLayout.margin, y: 105)
                                .transition(.opacity)
                        }
                        Schedule(race: round.race, weather: paddock.extras[round.id]?.weather, now: moment.date)
                            .offset(y: HeroLayout.timeline)
                    }
                }
                if let track = Track.named(round.race.circuit.circuitId) {
                    LapReadout(pole: paddock.poleLap(on: track.info.id), place: state.place)
                        .frame(width: 200, height: track.readout.height, alignment: track.readout.minY < 100 ? .topTrailing : .bottomTrailing)
                        .offset(x: track.readout.maxX - 200, y: track.readout.minY)
                }
                if state.isAtLights, !state.isPlaying, state.shown == paddock.home {
                    Text(state.best.map { "Practice start · best \(reactionText($0)) s" } ?? "Practice start")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.white.opacity(0.78))
                        .frame(height: HeroLayout.lights.height)
                        .offset(x: HeroLayout.lights.maxX + 8, y: HeroLayout.lights.minY)
                        .transition(.opacity)
                }
            } else {
                NoCalendar(error: paddock.syncError)
                    .offset(x: HeroLayout.margin, y: 17)
            }
        }
        .animation(.easeOut(duration: 0.14), value: state.isAtLights)
        .animation(.easeOut(duration: 0.16), value: state.isPlaying)
        .frame(width: HeroLayout.size.width, height: HeroLayout.size.height)
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
        .environment(\.logoShelf, paddock.logoShelf)
        .ignoresSafeArea()
    }

    /// Where the weekend is along the row of its sessions; 0 before the first one
    static func progress(of sessions: [Session], at now: Date) -> CGFloat {
        guard let first = sessions.first, now > first.start else { return 0 }
        let column = Schedule.width(of: sessions.count)
        guard let last = sessions.last, now < last.end else { return HeroLayout.size.width - HeroLayout.margin }
        let index = sessions.lastIndex { $0.start <= now } ?? 0
        let end = index + 1 < sessions.count ? sessions[index + 1].start : sessions[index].end
        let part = now.timeIntervalSince(sessions[index].start) / max(end.timeIntervalSince(sessions[index].start), 1)
        return (CGFloat(index) + CGFloat(min(part, 1))) * column
    }
}

/// 0.2364 → "0.236"
func reactionText(_ seconds: TimeInterval) -> String { String(format: "%.3f", seconds) }

// MARK: - Which round

private struct RoundHeading: View {
    let round: Round

    var body: some View {
        let title = round.race.titleParts
        VStack(alignment: .leading, spacing: 0) {
            Text(round.title)
                .font(.system(size: 11, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(.white.opacity(0.76))
                .frame(height: 14)
            Text(title.name)
                .font(.system(size: 30, weight: .bold).width(.expanded))
                .tracking(-0.4)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .frame(width: 246, height: 34, alignment: .leading)
                .padding(.top, 4)
            HStack(spacing: 8) {
                if !title.rest.isEmpty { Text(title.rest).font(.system(size: 13, weight: .medium)).fixedSize() }
                if let circuit = Circuits.named(round.race.circuit.circuitId) { LocalTime(circuit: circuit) }
            }
            .frame(width: 246, alignment: .leading)
            .foregroundStyle(.white.opacity(0.84))
            .lineLimit(1)
            .frame(height: 17)
        }
        .shadow(color: .black.opacity(0.18), radius: 3, y: 1)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

/// What time it is at the circuit. It explains the colour of the sky.
private struct LocalTime: View {
    let circuit: CircuitInfo

    var body: some View {
        TimelineView(.everyMinute) { moment in
            let altitude = sunAltitude(latitude: circuit.latitude, longitude: circuit.longitude, at: moment.date)
            let time = Self.text(moment.date, in: circuit.timeZone)
            HStack(spacing: 4) {
                Image(systemName: altitude > 6 ? "sun.max.fill" : altitude > -6 ? "sun.horizon.fill" : "moon.fill")
                    .font(.system(size: 10))
                ViewThatFits(in: .horizontal) {
                    Text("\(circuit.locality) \(time)")
                    Text(time)
                }
                .font(.system(size: 11, weight: .medium))
                .monospacedDigit()
            }
            .foregroundStyle(.white.opacity(0.7))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(time) in \(circuit.locality)")
        }
    }

    private static func text(_ date: Date, in zone: String) -> String {
        clockFormatter.timeZone = TimeZone(identifier: zone)
        return clockFormatter.string(from: date)
    }

    private static let clockFormatter = Formats.make("HH:mm")
}

private struct NoCalendar: View {
    let error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(error == nil ? "Getting the calendar…" : "No calendar yet")
                .font(.system(size: 22, weight: .bold).width(.expanded))
            if let error {
                Text("It couldn't be downloaded: \(error).").font(.system(size: 13)).foregroundStyle(.white.opacity(0.76))
            }
        }
    }
}

// MARK: - How long until it begins

private struct RoundStatus: View {
    let round: Round
    let winner: Winner?
    /// Of the winner's team
    let logo: TeamLogo?
    let now: Date

    var body: some View {
        let sessions = round.race.sessions
        switch round.race.stage(at: now) {
        case .upcoming(let index):
            let session = sessions[index]
            if session.timeKnown {
                Countdown(name: session.name, remaining: Remaining(until: session.start, now: now))
            } else {
                Big(caption: session.name, text: Formats.day.string(from: session.start))
            }
        case .live(let index):
            Live(session: sessions[index], now: now)
        case .finished:
            if let winner {
                Big(caption: "Winner", text: winner.name, detail: winner.team, logo: logo)
            } else {
                Big(caption: "Race", text: "Finished")
            }
        }
    }
}

private struct Big: View {
    let caption: String
    let text: String
    var detail: String?
    var logo: TeamLogo?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(caption).font(.system(size: 11, weight: .medium)).foregroundStyle(.white.opacity(0.7)).frame(height: 14)
            HStack(spacing: 10) {
                if let logo { Logo(logo: logo, side: 33, room: CGSize(width: 52, height: 38)) }
                VStack(alignment: .leading, spacing: 0) {
                    Text(text)
                        .font(.system(size: 24, weight: .semibold).width(.expanded))
                        .tracking(-0.2)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .frame(width: logo == nil ? 236 : 182, height: 28, alignment: .leading)
                    if let detail {
                        Text(detail).font(.system(size: 11, weight: .medium)).foregroundStyle(.white.opacity(0.76)).frame(height: 14)
                    }
                }
            }
        }
        .shadow(color: .black.opacity(0.16), radius: 3, y: 1)
        .accessibilityElement(children: .combine)
    }
}

private struct Countdown: View {
    let name: String
    let remaining: Remaining

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("\(name) starts in")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.white.opacity(0.7))
                .frame(height: 14)
            HStack(spacing: 13) {
                if remaining.days > 0 { part("\(remaining.days)", remaining.days == 1 ? "day" : "days") }
                part(String(format: "%02d", remaining.hours), "hours")
                part(String(format: "%02d", remaining.minutes), "min")
                part(String(format: "%02d", remaining.seconds), "sec")
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(name) starts in \(remaining.days) days, \(remaining.hours) hours and \(remaining.minutes) minutes")
    }

    private func part(_ value: String, _ unit: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            RollingNumber(text: value).fixedSize()
            Text(unit)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.white.opacity(0.66))
                .frame(height: 12)
        }
        .fixedSize()
    }
}

private struct Live: View {
    let session: Session
    let now: Date

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 5) {
                Circle().frame(width: 6, height: 6)
                Text("LIVE").font(.system(size: 11, weight: .bold)).tracking(0.4)
            }
            .padding(.horizontal, 7)
            .frame(height: 18)
            .background(Color(.sRGB, red: 0.93, green: 0.16, blue: 0.13), in: .capsule)
            Text(session.name)
                .font(.system(size: 24, weight: .semibold).width(.expanded))
                .frame(height: 29)
            Text("Started \(countdown(now.timeIntervalSince(session.start))) ago")
                .font(.system(size: 11, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(.white.opacity(0.7))
        }
        .shadow(color: .black.opacity(0.16), radius: 3, y: 1)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - When the sessions are

struct Schedule: View {
    let race: Race
    let weather: [WeatherPoint]?
    let now: Date

    static func width(of count: Int) -> CGFloat {
        (HeroLayout.size.width - HeroLayout.margin) / CGFloat(max(count, 1))
    }

    var body: some View {
        let sessions = race.sessions
        let stage = race.stage(at: now)
        HStack(alignment: .top, spacing: 0) {
            ForEach(Array(sessions.enumerated()), id: \.offset) { index, session in
                cell(session, isNext: stage == .upcoming(index), isLive: stage == .live(index), isRace: index == sessions.count - 1)
                    .frame(width: Self.width(of: sessions.count), alignment: .leading)
            }
        }
        .padding(.leading, HeroLayout.margin)
    }

    private func cell(_ session: Session, isNext: Bool, isLive: Bool, isRace: Bool) -> some View {
        let isOver = session.end <= now
        return VStack(alignment: .leading, spacing: 0) {
            Text(session.name)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.white.opacity(isNext || isLive ? 1 : isOver ? 0.55 : 0.76))
                .frame(height: 14)
            HStack(spacing: 7) {
                Text(session.timeKnown ? Formats.clock.string(from: session.start) : "TBC")
                    .font(.system(size: 15, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(.white.opacity(isOver ? 0.62 : 1))
                if isRace, let weather, !isOver { Forecast(points: weather) }
            }
            .frame(height: 19)
            Text(Formats.day.string(from: session.start))
                .font(.system(size: 11))
                .foregroundStyle(.white.opacity(isOver ? 0.5 : 0.68))
                .frame(height: 14)
        }
        .lineLimit(1)
        .padding(.top, 11)
        .overlay(alignment: .topLeading) {
            Node(isOver: isOver, isNext: isNext, isLive: isLive).offset(y: -3)
        }
        .accessibilityElement(children: .combine)
    }
}

/// A session on the edge of the road: over, under way, next, or still to come
private struct Node: View {
    let isOver: Bool
    let isNext: Bool
    let isLive: Bool

    var body: some View {
        Circle()
            .fill(isLive ? Color(.sRGB, red: 1, green: 0.27, blue: 0.23) : isNext || isOver ? .white : Color(.sRGB, red: 0.08, green: 0.1, blue: 0.16))
            .overlay { Circle().strokeBorder(.white.opacity(isLive ? 1 : 0.85), lineWidth: 1.5) }
            .frame(width: 7, height: 7)
            .scaleEffect(isLive || isNext ? 1.3 : 1)
            .accessibilityHidden(true)
    }
}

/// The race hour by hour: start, one hour in, finish
private struct Forecast: View {
    let points: [WeatherPoint]

    var body: some View {
        HStack(spacing: 3) {
            ForEach(Array(points.enumerated()), id: \.offset) { _, point in
                Image(systemName: weatherSymbol(code: point.code, isDay: point.isDay))
                    .symbolRenderingMode(.multicolor)
                    .font(.system(size: 12))
                    .frame(width: 17)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Self.words(points))
    }

    static func words(_ points: [WeatherPoint]) -> String {
        let words = points.map { weatherWords(code: $0.code).lowercased() }
        guard words.count == 3 else { return "" }
        return Set(words).count == 1 ? "Forecast: \(words[0])"
            : "Forecast: \(words[0]) at the start, \(words[1]) after an hour, \(words[2]) at the finish"
    }
}

// MARK: - The lap that is replayed

private struct LapReadout: View {
    let pole: PoleLap?
    let place: LapPlace?

    var body: some View {
        ZStack(alignment: .trailing) {
            if let place {
                VStack(alignment: .trailing, spacing: 0) {
                    Text(Self.clock(place.time)).font(.system(size: 20, weight: .semibold).width(.expanded)).frame(height: 22)
                    Text(place.corner.map { "Turn \($0)" } ?? "Estimated lap")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.white.opacity(0.7))
                        .frame(height: 14)
                }
                .transition(.opacity)
            } else if let pole {
                VStack(alignment: .trailing, spacing: 0) {
                    Text("\(pole.code) \(lapText(pole.trace.lapTime))").font(.system(size: 11, weight: .semibold)).foregroundStyle(.white.opacity(0.76)).frame(height: 14)
                    Text(verbatim: "Pole \(pole.year)").font(.system(size: 11)).foregroundStyle(.white.opacity(0.62)).frame(height: 14)
                }
                .transition(.opacity)
            }
        }
        .monospacedDigit()
        .animation(.easeOut(duration: 0.14), value: place == nil)
        .shadow(color: .black.opacity(0.4), radius: 2.5, y: 1)   // floodlights may pass behind it
        .accessibilityElement(children: .combine)
    }

    /// 63.42 → "1:03.4"
    static func clock(_ seconds: Double) -> String {
        let tenths = Int((seconds * 10).rounded())
        return String(format: "%d:%02d.%d", tenths / 600, tenths / 10 % 60, tenths % 10)
    }
}

// MARK: - Practice start

private struct PracticeText: View {
    let state: HeroState

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            switch state.lights {
            case .reacted(let reaction):
                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    Text(reactionText(reaction)).font(.system(size: 27, weight: .bold).width(.expanded)).monospacedDigit()
                    Text("s").font(.system(size: 14, weight: .semibold))
                }
                .frame(height: 30)
                note(verdict(reaction))
            case .jumpStart:
                Text("Jump start").font(.system(size: 22, weight: .bold).width(.expanded)).frame(height: 30)
                note("Wait until all five lights are out")
            default:
                Text("Click when the lights go out").font(.system(size: 13, weight: .semibold)).frame(height: 18)
                note("or press Space")
            }
        }
        .shadow(color: .black.opacity(0.18), radius: 3, y: 1)
        .accessibilityElement(children: .combine)
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.system(size: 11, weight: .medium)).monospacedDigit().foregroundStyle(.white.opacity(0.74)).frame(height: 14)
    }

    private func verdict(_ reaction: TimeInterval) -> String {
        if state.isNewBest { return "Your best so far" }
        guard let best = state.best, best < reaction else { return reaction < 0.25 ? "As quick as a Formula 1 driver" : "Formula 1 drivers need about 0.2 s" }
        return "Best \(reactionText(best)) s · Formula 1 drivers need about 0.2 s"
    }
}

// MARK: - Formats

/// Times are in the time zone of the Mac, in English and with 24 hours like the rest of the panel.
@MainActor
enum Formats {
    /// "Sat 28 Nov"
    static let day = make("EEE d MMM")
    /// "17:30"
    static let clock = make("HH:mm")

    static func make(_ format: String) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_AU")
        formatter.timeZone = .autoupdatingCurrent
        formatter.dateFormat = format
        return formatter
    }
}
