import AppKit
import Testing
@testable import PitBoard

/// Every circuit PitBoard has an outline of
private let circuits = Circuits.table.map(\.id)

@Suite struct OutlineTests {
    private func line(_ id: String) throws -> TrackLine {
        let info = try #require(Circuits.named(id))
        return TrackLine(outline: info.outline, rotation: info.rotation)
    }

    @Test func everyCircuitIsThereOnce() {
        #expect(Set(circuits).count == circuits.count)
        #expect(Set(Circuits.table.map(\.openF1Key)).count == circuits.count)
        #expect(Circuits.named("nordschleife") == nil)
        #expect(Circuits.withOpenF1Key(nil) == nil)
    }

    @Test(arguments: circuits) func isACircuit(id: String) throws {
        let info = try #require(Circuits.named(id))
        let line = try line(id)
        #expect(line.points.count == TrackLine.count)
        #expect((3000...7100).contains(line.length))
        #expect(TimeZone(identifier: info.timeZone) != nil)
        // Evenly spaced
        let step = line.length / Double(TrackLine.count)
        for i in line.points.indices {
            let piece = (line.points[(i + 1) % line.points.count] - line.points[i]).length
            #expect(piece > step * 0.7 && piece < step * 1.05)
        }
    }

    /// The circuit, its numbers and the texts on the left never touch.
    @Test(arguments: circuits) func leavesRoomForTheNumbers(id: String) throws {
        let (shape, readout) = Track.arrange(try line(id))
        let bounds = ClosedLine.bounds(shape).insetBy(dx: -HeroLayout.kerb / 2, dy: -HeroLayout.kerb / 2)
        #expect(CGRect(origin: .zero, size: HeroLayout.size).contains(bounds))
        #expect(bounds.minX > HeroLayout.margin + 240)
        #expect(bounds.maxY < HeroLayout.horizon)
        #expect(HeroLayout.readouts.contains(readout))
        let room = readout.insetBy(dx: -HeroLayout.kerb / 2 - 4, dy: -HeroLayout.kerb / 2 - 4)
        #expect(!shape.contains { room.contains(CGPoint($0)) })
    }

    /// Nobody has driven a lap in Madrid yet, so the car goes by the shape of the track.
    @Test(arguments: circuits) func anEstimatedLapIsPlausible(id: String) throws {
        let line = try line(id)
        let lap = LapTrace.estimated(on: line)
        #expect((55...125).contains(lap.lapTime))
        #expect(lap.speed.allSatisfy { (8...90).contains($0) })
        #expect(zip(lap.time, lap.time.dropFirst()).allSatisfy { $0 < $1 })
        // Driving around at that pace takes as long as the lap.
        var place = 0.0, seconds = 0.0
        while place < 1 {
            place += lap.pace(at: place) / 100
            seconds += 0.01
        }
        #expect(abs(seconds - lap.lapTime) < 0.5)
    }

    @Test func oneCircuitBendsIntoTheNext() throws {
        let from = Track.arrange(try line("bahrain")).shape, to = Track.arrange(try line("jeddah")).shape
        let bend = TrackBend(from: from, to: to)
        let start = bend.line(at: 0, within: HeroLayout.track), end = bend.line(at: 1, within: HeroLayout.track)
        // The ends look like the circuits themselves.
        for (line, shape) in [(start, from), (end, to)] {
            #expect(line.allSatisfy { Lap.nearest(to: $0, on: shape).distance < 1 })
        }
        for part in [0.25, 0.5, 0.75] {
            let line = bend.line(at: part, within: HeroLayout.track)
            #expect(line.count == TrackLine.count)
            #expect(HeroLayout.track.insetBy(dx: -1, dy: -1).contains(ClosedLine.bounds(line)))
        }
    }
}

@Suite struct LapTests {
    /// A square of one kilometre
    private let square = [Vector(0, 0), Vector(250, 0), Vector(250, 250), Vector(0, 250)]

    @Test func goesRoundAndRound() {
        #expect(Lap.wrapped(1.25) == 0.25)
        #expect(Lap.wrapped(-0.25) == 0.75)
        #expect(Lap.point(at: 0.125, on: square) == Vector(125, 0))
        #expect(Lap.point(at: 1.875, on: square) == Vector(0, 125))
        #expect(abs(Lap.distance(from: 0.9, to: 0.1) - 0.2) < 1e-12)
        #expect(abs(Lap.distance(from: 0.1, to: 0.9) + 0.2) < 1e-12)
    }

    @Test func findsThePlaceNextToThePointer() {
        let free = Lap.nearest(to: Vector(125, 10), on: square)
        #expect(abs(free.position - 0.125) < 1e-9 && abs(free.distance - 10) < 1e-9)
        // A car on the opposite side doesn't jump across.
        let held = Lap.nearest(to: Vector(125, 10), on: square, around: 0.625)
        #expect(abs(Lap.distance(from: 0.625, to: held.position)) <= 0.12)
    }

    /// Telemetry the way OpenF1 sends it: positions that jitter, speeds with gaps, a clock that isn't in step
    @Test func laysTelemetryOntoTheCircuit() throws {
        let info = try #require(Circuits.named("bahrain"))
        let track = TrackLine(outline: info.outline, rotation: 0)
        let truth = LapTrace.estimated(on: track)
        var places: [LapTrace.Place] = [], readings: [LapTrace.Reading] = []
        var dice = Dice()
        func place(at time: Double) -> Double {
            let wrapped = (time + truth.lapTime).truncatingRemainder(dividingBy: truth.lapTime)
            let after = truth.time.firstIndex { $0 > wrapped } ?? truth.time.count
            let from = truth.time[after - 1], to = after < truth.time.count ? truth.time[after] : truth.lapTime
            return (Double(after - 1) + (wrapped - from) / (to - from)) / Double(truth.time.count)
        }
        for time in stride(from: -0.5, through: truth.lapTime + 0.5, by: 0.27) {
            let point = Lap.point(at: place(at: time), on: track.points)
            // y points up in telemetry, and nobody knows where its origin is.
            let jitter = Vector(.random(in: -1.5...1.5, using: &dice), .random(in: -1.5...1.5, using: &dice))
            places.append(.init(time: time, x: point.x + 700 + jitter.x, y: -point.y - 300 + jitter.y))
        }
        for time in stride(from: -0.4, through: truth.lapTime + 0.4, by: 0.24) {
            readings.append(.init(time: time, speed: Lap.value(at: place(at: time), in: truth.speed), gear: 4, isValid: !(20...20.4).contains(time)))
        }
        let lap = try #require(LapTrace.measured(places: places, readings: readings, lapTime: truth.lapTime, outline: info.outline))
        #expect(lap.lapTime == truth.lapTime)
        #expect(lap.time[0] == 0)
        for position in stride(from: 0.05, to: 1, by: 0.05) {
            #expect(abs(lap.time(at: position) - truth.time(at: position)) < 0.3)
        }
        #expect(lap.gear.allSatisfy { $0 == 4 })

        #expect(lap.throttle == nil && lap.flap == nil)   // nothing was said about them

        // The same lap doesn't fit onto another circuit.
        let other = try #require(Circuits.named("monaco"))
        #expect(LapTrace.measured(places: places, readings: readings, lapTime: truth.lapTime, outline: other.outline) == nil)
        #expect(LapTrace.measured(places: [], readings: [], lapTime: 90, outline: info.outline) == nil)
    }

    @Test func namesTheClosestCorner() {
        let lap = PoleLap(circuitId: "bahrain", year: 2025, code: "PIA", name: nil, colour: nil,
                          trace: LapTrace(speed: [1], gear: [1], time: [0], lapTime: 1),
                          corners: [Corner(number: 1, letter: nil, position: 0.05), Corner(number: 9, letter: "A", position: 0.5), Corner(number: 15, letter: nil, position: 0.96)])
        #expect(lap.corner(at: 0.99)?.name == "15")
        #expect(lap.corner(at: 0.02)?.name == "1")
        #expect(lap.corner(at: 0.4)?.name == "9A")
    }
}

@Suite struct SkyTests {
    @Test func knowsWhereTheSunIs() {
        // Noon and midnight on the equator at the equinox
        #expect(sunAltitude(latitude: 0, longitude: 0, at: moment("2027-03-20 12:00")) > 85)
        #expect(sunAltitude(latitude: 0, longitude: 0, at: moment("2027-03-20 00:00")) < -85)
        // Seven in the evening in Sakhir, two in the afternoon in Melbourne
        #expect(sunAltitude(latitude: 26.03, longitude: 50.51, at: moment("2027-03-14 16:00")) < -6)
        #expect(sunAltitude(latitude: -37.85, longitude: 144.97, at: moment("2027-04-04 04:00")) > 25)
    }
}

@Suite @MainActor struct PanelTests {
    private let screen = CGRect(x: 0, y: 0, width: 1920, height: 1205)

    @Test func opensUnderItsItem() {
        let frame = Panel.place(under: CGRect(x: 1123, y: 1205, width: 37, height: 38), in: screen)
        #expect(frame == CGRect(x: 1123, y: 1204 - PanelStyle.height, width: PanelStyle.width, height: PanelStyle.height))
    }

    @Test func opensInTheCornerWithoutItsItem() {
        let item = CGRect(x: 1123, y: 1205, width: 37, height: 38)
        #expect(Panel.visible(item, in: screen) == item)
        for nowhere in [CGRect.zero, CGRect(x: 0, y: 1243, width: 0, height: 0), CGRect(x: -3000, y: 1205, width: 37, height: 38)] {
            let frame = Panel.place(under: Panel.visible(nowhere, in: screen), in: screen)
            #expect(screen.contains(frame) && frame.size == CGSize(width: PanelStyle.width, height: PanelStyle.height))
            #expect(frame.maxX == screen.maxX - PanelStyle.screenMargin)
        }
    }

    @Test func staysOnTheScreen() {
        let right = Panel.place(under: CGRect(x: 1880, y: 1205, width: 37, height: 38), in: screen)
        #expect(right.maxX == screen.maxX - PanelStyle.screenMargin)
        let low = Panel.place(under: CGRect(x: 100, y: 560, width: 37, height: 24), in: CGRect(x: 0, y: 0, width: 1000, height: 560))
        #expect(low.minY >= PanelStyle.screenMargin)
        #expect(low.height < PanelStyle.height)
    }

    @Test func theCardsFillTheStage() {
        let stage = CGRect(origin: .zero, size: PanelStyle.stageSize)
        for card in Card.allCases {
            #expect(stage.contains(card.frame))
            for other in Card.allCases where other != card { #expect(!card.frame.insetBy(dx: -9, dy: -9).intersects(other.frame)) }
        }
    }

    @Test func oneCardAtATime() {
        let state = StageState()
        state.toggle(.drivers)
        #expect(state.open == .drivers)
        state.toggle(.circuit)
        #expect(state.open == .circuit && state.front == .circuit)
        state.toggle(.circuit)
        #expect(state.open == nil)
        #expect(state.front == .circuit)   // still on its way back
        state.reset()
        #expect(state.front == nil)
    }

    @Test func theLogoFitsIntoTheMenuBar() throws {
        let drawn = Art.canvas(480, 120) { $0.fill(CGRect(x: 0, y: 0, width: 480, height: 120)) }, file = try #require(drawn)
        let logo = try #require(MenuBarLogo.image(of: file))
        #expect(logo.size == CGSize(width: 52, height: 13))
        #expect(logo.representations.map(\.pixelsHigh) == [13, 26, 39])
        #expect(!logo.isTemplate)   // it stays red
        // Until it has been downloaded
        #expect(MenuBarLogo.image(of: nil)?.isTemplate == true)
    }
}
