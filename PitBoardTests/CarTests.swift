import AppKit
import Testing
@testable import PitBoard

private let circuits = Circuits.table.map(\.id)

@Suite struct CarSystemsTests {
    private func lap(_ id: String) throws -> (track: TrackLine, trace: LapTrace, info: CircuitInfo) {
        let info = try #require(Circuits.named(id))
        let track = TrackLine(outline: info.outline, rotation: info.rotation)
        return (track, LapTrace.estimated(on: track), info)
    }

    @Test(arguments: circuits, [CarRules.drs, .straightMode]) func theBatteryEndsAsFullAsItBegan(id: String, rules: CarRules) throws {
        let (track, trace, info) = try lap(id)
        let systems = CarSystems(trace: trace, track: track, rules: rules, zones: info.straightModeZones)
        #expect(systems.charge.allSatisfy { (0...1).contains($0) })
        var energy = 0.0, swing = 0.0
        for i in systems.power.indices {
            let seconds = (i + 1 < trace.time.count ? trace.time[i + 1] : trace.lapTime) - trace.time[i]
            energy += systems.power[i] * seconds / 1000
            swing += abs(systems.power[i]) * seconds / 1000
        }
        #expect(swing > 1)
        #expect(abs(energy) < 0.05 * swing)
        // The motor never drives the car while the driver brakes, and never gives more than it may.
        for i in systems.power.indices {
            if systems.brake[i] > 0.5, systems.brake[(i + 511) % 512] > 0.5 { #expect(systems.power[i] <= 0) }
            #expect(systems.power[i] <= (rules == .drs ? 120 : 350))
        }
        #expect(systems.gear.allSatisfy { (1...8).contains($0) })
        #expect(systems.revs.allSatisfy { (0...1).contains($0) })
    }

    @Test(arguments: circuits) func theWingsAreFlatOnTheStraightsOnly(id: String) throws {
        let (track, trace, info) = try lap(id)
        let systems = CarSystems(trace: trace, track: track, rules: .straightMode, zones: info.straightModeZones)
        #expect(systems.zones.count <= info.straightModeZones ?? 4)
        for i in systems.isOpen.indices where systems.isOpen[i] {
            #expect(systems.brake[i] < 0.1)
            #expect(trace.speed[i] > 40)
        }
        if id == "monaco" { #expect(systems.zones.isEmpty) } else { #expect(!systems.zones.isEmpty) }
        for zone in systems.zones { #expect(zone.upperBound - zone.lowerBound > 0.01 && zone.lowerBound >= 0 && zone.upperBound < 2) }
    }

    @Test func untilTwentyTwentyFiveTheFlapWasMeasured() throws {
        #expect(CarRules(year: 2025) == .drs && CarRules(year: 2026) == .straightMode)
        var (track, trace, _) = try lap("bahrain")
        trace.flap = trace.speed.indices.map { (100..<150).contains($0) || $0 >= 500 || $0 < 20 }
        let systems = CarSystems(trace: trace, track: track, rules: .drs)
        #expect(systems.isOpen == trace.flap)
        #expect(systems.zones.count == 2)
        #expect(systems.zones.contains { $0.contains(1.01) })   // across the start line
    }

    @Test func theMotorFadesOutTowardsTheTopSpeed() {
        #expect(CarRules.straightMode.deployment(at: 200) == 350)
        #expect(CarRules.straightMode.deployment(at: 300) == 300)
        #expect(CarRules.straightMode.deployment(at: 345) == 0)
        #expect(CarRules.drs.deployment(at: 330) == 120)
    }

    @Test func theFasterTheHigherTheGear() {
        #expect(CarSystems.gear(at: 0) == 1)
        #expect(CarSystems.gear(at: 100) == 2)
        #expect(CarSystems.gear(at: 330) == 8)
    }
}

@Suite @MainActor struct PictureTests {
    @Test(arguments: TeamCar.allCases) func everyCarIsComplete(car: TeamCar) throws {
        let sheet = try #require(CarSheet.shared), measures = sheet[car], common = sheet.common
        func picture(_ name: String) throws -> CGImage { try #require(Art.named("\(car.rawValue)-\(name)"), "\(car.rawValue)-\(name)") }
        let side = try picture("side")
        #expect(abs(Double(side.width) - common.width * common.pixels) <= 1)
        #expect(abs(Double(side.height) - common.height * common.pixels) <= 1)
        let wing = try picture("rear"), part = measures.rear
        #expect(wing.width == part[2] && wing.height == part[3] * (common.states - 1))
        #expect(CGRect(x: 0, y: 0, width: side.width, height: side.height).contains(CGRect(x: part[0], y: part[1], width: part[2], height: part[3])))
        for name in ["wheel-front", "wheel-rear"] {
            let wheel = try picture(name)
            #expect(wheel.width == wheel.height * 2)
        }
        _ = try picture("shadow")
        _ = try picture("top")

        let pictures = try #require(CarPictures.of(car))
        #expect(pictures.side(rear: 0) !== pictures.side(rear: common.states - 1))
        #expect(LargeCar(car, scale: 2) != nil)
    }

    @Test func theSceneryIsThere() {
        for name in ["road", "streaks", "kerb", "kerb-fast", "skyline", "skyline-lights"] {
            #expect(Art.named("scene-\(name)")?.width == Int(HeroLayout.size.width) * 2)
        }
        for name in ["lamp-off", "lamp-on"] { #expect(Art.named(name) != nil) }
    }

    @Test func paintChangesOnlyThePaint() throws {
        let red = try #require(Painted.tyre.image(Paint(0xED1131))), blue = try #require(Painted.tyre.image(Paint(0x1868DB)))
        #expect(red.width == blue.width && red.height == blue.height)
        #expect(Painted.tyre.image(Paint(0xED1131)) === red)
    }

    @Test func theFourTeamsHaveTheirOwnCar() {
        #expect(TeamCar(constructorId: "red_bull") == .redbull)
        #expect(TeamCar(constructorId: "ferrari") == .ferrari)
        #expect(TeamCar(constructorId: "alpine") == nil)
    }

    @Test func roundAndRound() {
        #expect(TeamCar.ferrari.next() == .mercedes)
        #expect(TeamCar.mclaren.next() == .ferrari)
        #expect(TeamCar.ferrari.next(-1) == .mclaren)
    }

    /// Whatever the wings and the battery do has a colour of its own.
    @Test func theColoursCanBeToldApart() {
        let paints = [WingPaint.open, EnergyPaint.deploy, EnergyPaint.recharge]
        for (index, a) in paints.enumerated() {
            for b in paints[(index + 1)...] { #expect(abs(a.red - b.red) + abs(a.green - b.green) + abs(a.blue - b.blue) > 0.7) }
        }
    }

    /// Between the dots on its left and the display on its right
    @Test(arguments: TeamCar.allCases) func theCarHasItsPlace(car: TeamCar) throws {
        let picture = try #require(Art.named("\(car.rawValue)-side")), bytes = picture.dataProvider?.data as Data?, data = try #require(bytes)
        let columns = (0..<picture.width).filter { x in (0..<picture.height).contains { data[$0 * picture.bytesPerRow + x * 4 + 3] > 127 } }
        let scale = HeroLayout.carScale / (CarSheet.shared?.common.pixels ?? 1)
        #expect(HeroLayout.car.minX + CGFloat(try #require(columns.first)) * scale > HeroLayout.picker.midX + 11)
        #expect(HeroLayout.car.minX + CGFloat(try #require(columns.last)) * scale < HeroLayout.display.minX - 6)
    }

    @Test func theDisplayFitsBesideTheCar() {
        let picture = CGRect(origin: .zero, size: HeroLayout.size)
        for area in [HeroLayout.car, HeroLayout.display, HeroLayout.picker] { #expect(picture.contains(area)) }
        // The open flap has room below the button.
        let top = TeamCar.allCases.compactMap { CarSheet.shared?[$0].rear[1] }.min() ?? 0
        #expect(HeroLayout.lights.maxY + 4 < HeroLayout.car.minY + CGFloat(top) / 2)
        #expect(HeroLayout.display.maxY < HeroLayout.timeline)
        for index in TeamCar.allCases.indices { #expect(HeroLayout.picker.insetBy(dx: -0.1, dy: -0.1).contains(HeroControls.dot(index))) }
    }
}
