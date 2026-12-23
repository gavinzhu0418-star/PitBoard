import Foundation
import Testing
@testable import PitBoard

@Suite struct SpringTests {
    @Test func getsThereAndStays() {
        var value = SpringValue(0, spring: .page)
        value.retarget(1)
        var highest = 0.0
        for _ in 0..<120 {
            value.advance(by: 1 / 60)
            highest = max(highest, value.value)
        }
        #expect(value.isSettled)
        #expect(value.value == 1)
        #expect(highest <= 1)   // damping 1: no overshoot
    }

    @Test func aFlickMayOvershootALittle() {
        var value = SpringValue(0, spring: .pageFlick)
        value.retarget(1)
        value.setVelocity(12)
        var highest = 0.0
        for _ in 0..<180 {
            value.advance(by: 1 / 60)
            highest = max(highest, value.value)
        }
        #expect(highest > 1)
        #expect(value.isSettled)
    }

    /// Slow and fast screens, and hitches, all end up in the same place.
    @Test func doesNotDependOnTheFrameRate() {
        var fine = SpringValue(0, spring: .gantry), coarse = fine
        fine.retarget(1)
        coarse.retarget(1)
        for _ in 0..<24 { fine.advance(by: 1 / 240) }
        coarse.advance(by: 0.1)
        #expect(abs(fine.value - coarse.value) < 1e-9)
        #expect(abs(fine.velocity - coarse.velocity) < 1e-7)
    }

    /// Turned round on the way, it keeps its place and its speed.
    @Test func turnsRoundWithoutAJump() {
        var value = SpringValue(0, spring: .page)
        value.retarget(1)
        for _ in 0..<6 { value.advance(by: 1 / 60) }
        let place = value.value, speed = value.velocity
        value.retarget(0)
        #expect(value.value == place && value.velocity == speed)
        value.advance(by: 1 / 1000)
        #expect(abs(value.value - place) < 0.01)
        #expect(value.velocity > 0)
    }
}

@Suite struct GestureTests {
    @Test func givesWayLessAndLessPastTheEnd() {
        let first = GesturePhysics.resisted(1.2, in: 0...1) - 1, second = GesturePhysics.resisted(1.4, in: 0...1) - 1
        #expect(first > 0 && first < 0.2)
        #expect(second - first < first)
        #expect(GesturePhysics.resisted(0.5, in: 0...1) == 0.5)
        for raw in [-0.8, -0.1, 0.3, 1.05, 2.5] {
            #expect(abs(GesturePhysics.unresisted(GesturePhysics.resisted(raw, in: 0...1), in: 0...1) - raw) < 1e-9)
        }
    }

    @Test func aFasterFlickGoesFurther() {
        #expect(GesturePhysics.projectedTravel(velocity: 0) == 0)
        #expect(abs(GesturePhysics.projectedTravel(velocity: 2) - 0.998) < 1e-9)
        #expect(GesturePhysics.projectedTravel(velocity: -4) < GesturePhysics.projectedTravel(velocity: -2))
    }

    @Test func aPointerThatStoppedHasNoSpeed() {
        var tracker = VelocityTracker()
        for i in 0..<10 { tracker.add(Double(i) * 10, at: 1 + Double(i) / 100) }
        #expect(abs(tracker.velocity(at: 1.09) - 1000) < 1)
        #expect(tracker.velocity(at: 1.5) == 0)
        tracker.reset()
        #expect(tracker.velocity(at: 1.09) == 0)
    }
}

@Suite struct SwipeTests {
    private typealias Sample = SwipeRecognizer.Sample

    /// Sends the same movement ten times in a row, a hundredth of a second apart.
    private func swipe(_ x: Double, _ y: Double) -> [SwipeRecognizer.Event] {
        var recognizer = SwipeRecognizer()
        var events = [recognizer.handle(Sample(phase: .began, x: 0, y: 0, time: 1))]
        for i in 1...10 { events.append(recognizer.handle(Sample(phase: .changed, x: x, y: y, time: 1 + Double(i) / 100))) }
        events.append(recognizer.handle(Sample(phase: .ended, x: 0, y: 0, time: 1.1)))
        events.append(recognizer.handle(Sample(phase: .none, isMomentum: true, x: x, y: y, time: 1.12)))
        return events.compactMap { $0 }
    }

    @Test func followsTheFingers() {
        let events = swipe(-8, 1)
        #expect(events.first == .began)
        #expect(events.dropLast().last == .moved(-80))
        guard case .ended(let velocity)? = events.last else {
            Issue.record("The swipe has no end")
            return
        }
        #expect(abs(velocity + 800) < 1)
    }

    @Test func leavesScrollingAlone() {
        #expect(swipe(1, 8).isEmpty)
        #expect(swipe(0.3, 0.1).isEmpty)   // hardly moved
    }

    @Test func aWheelMovesOneRoundAtATime() {
        var recognizer = SwipeRecognizer()
        func turn(_ x: Double, _ time: Double) -> SwipeRecognizer.Event? {
            recognizer.handle(Sample(phase: .none, isPrecise: false, x: x, y: 0, time: time))
        }
        #expect(turn(-1, 1) == .stepped(1))
        #expect(turn(-1, 1.1) == nil)   // too soon
        #expect(turn(1, 2) == .stepped(-1))
        #expect(recognizer.handle(Sample(phase: .none, isPrecise: false, x: 0, y: 3, time: 3)) == nil)
    }
}

@Suite struct StartLightsTests {
    /// Runs the clock at 60 frames per second and returns every phase with the time it began.
    private func run(_ lights: inout StartLights, from start: Double, for seconds: Double) -> [(phase: StartLights.Phase, at: Double)] {
        var phases: [(phase: StartLights.Phase, at: Double)] = []
        for frame in 0...Int(seconds * 60) {
            let time = start + Double(frame) / 60
            if lights.advance(to: time) { phases.append((lights.phase, time)) }
        }
        return phases
    }

    @Test func fiveLightsOneSecondApart() throws {
        var lights = StartLights()
        lights.start(at: 100, hold: 1.5)
        let phases = run(&lights, from: 100, for: 7)
        #expect(phases.map(\.phase).prefix(5) == [.lighting(1), .lighting(2), .lighting(3), .lighting(4), .holding])
        #expect(phases.count == 6)
        for (a, b) in zip(phases.prefix(5), phases.prefix(5).dropFirst()) { #expect(abs(b.at - a.at - 1) < 0.02) }
        let out = try #require(phases.last)
        #expect(out.phase == .out(out.at))
        #expect(abs(out.at - phases[4].at - 1.5) < 0.02)
    }

    @Test func measuresFromTheMomentTheyGoOut() throws {
        var lights = StartLights()
        lights.start(at: 0, hold: 1)
        let phases = run(&lights, from: 0, for: 6)
        let out = try #require(phases.last?.at)
        lights.press(at: out + 0.234)
        guard case .reacted(let after) = lights.phase else {
            Issue.record("No reaction")
            return
        }
        #expect(abs(after - 0.234) < 1e-9)
        // The result goes away by itself.
        let hasChanged = lights.advance(to: out + 0.234 + StartLights.resultTime)
        #expect(hasChanged)
        #expect(lights.phase == .off)
    }

    @Test func tooEarlyIsAJumpStart() throws {
        var lights = StartLights()
        lights.start(at: 0, hold: 1)
        _ = run(&lights, from: 0, for: 2)
        lights.press(at: 2)
        #expect(lights.phase == .jumpStart)

        // Nobody is that quick: it was a guess.
        lights.start(at: 10, hold: 1)
        let phases = run(&lights, from: 10, for: 6)
        let out = try #require(phases.last?.at)
        lights.press(at: out + 0.05)
        #expect(lights.phase == .jumpStart)
    }

    @Test func givesUpOnSomebodyWhoLeft() {
        var lights = StartLights()
        lights.start(at: 0, hold: 1)
        let phases = run(&lights, from: 0, for: 12)
        #expect(phases.last?.phase == .off)
        lights.press(at: 13)
        #expect(lights.phase == .off)
    }
}
