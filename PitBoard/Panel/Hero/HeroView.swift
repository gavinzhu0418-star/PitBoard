import AppKit
import SwiftUI

/// The upper part of the panel. Everything that moves in it moves here, frame by frame, from where it is at the moment
/// and as fast as it is at the moment. So all of it can be caught, turned round and thrown at any time.
final class HeroView: NSView {
    let state = HeroState()

    private let paddock: Paddock
    private let canvas = NSView()
    private var scene: HeroScene?
    private let text: NSHostingView<HeroText>
    private let controls: HeroControlsHost

    private var link: CADisplayLink?
    private var lastFrame: CFTimeInterval = 0

    // MARK: Which round

    /// 0 is the first of all rounds. In between, one circuit is bent into the next.
    private var position = SpringValue(0, spring: .page)
    private var revision = -1
    private var bends: [Int: TrackBend] = [:]
    private var swipe = SwipeRecognizer()
    /// Where the rounds were when the fingers began to move them
    private var swipeOrigin: Double?

    // MARK: The car

    private enum Drive {
        /// Around and around, in time lapse
        case replay
        /// Following the pointer
        case held(SpringValue)
        /// Rolling up to the start line, and waiting there
        case grid(SpringValue)
    }

    /// In laps; goes on counting
    private var place = Double.random(in: 0..<1)
    private var drive = Drive.replay
    /// How many times faster than in reality
    private var rate = SpringValue(HeroView.timeLapse, spring: .pace)
    /// Laps per second on top, from being thrown; wears off
    private var push = 0.0
    private var focus = SpringValue(0, spring: .hover)
    /// 1 as long as the circuit on the screen stays
    private var presence = SpringValue(1, spring: Spring(response: 0.2))
    private var lastTelemetry: CFTimeInterval = 0

    private static let timeLapse = 3.0
    /// Around the pointer the lap takes as long as it really took.
    private static let slowMotion = 1.0
    /// The pole sitter's slot is a little behind the line.
    private static let slot = 0.0075

    // MARK: The large car

    private struct OnRoad {
        let car: TeamCar
        /// Points from where the chosen car is
        var x: SpringValue
    }

    /// The chosen car, and any that are still on their way out
    private var onRoad: [OnRoad] = []
    private var largeCar = LargeCar.Moment()
    private var display = WheelDisplay.Values()
    private var wings = SpringValue(0, spring: .wing)
    private var flow = SpringValue(0, spring: Spring(response: 0.18))
    /// Leaning forwards while it accelerates, and backwards under braking
    private var sway = SpringValue(0, spring: Spring(response: 0.5))
    private var speed = SpringValue(0, spring: Spring(response: 0.12))
    /// 1 while it is as fast as on the lap, less for a moment after a start
    private var pickUp = SpringValue(1, spring: .pace)
    private var carPress = SpringValue(0, spring: .press)
    /// How far the road has gone past, in points
    private var way = 0.0
    private var blur = 0.0
    private var energy = (flow: CarSystems.Flow.resting, since: 0.0)
    private var lastDisplay: CFTimeInterval = 0
    /// The display shows the name of the car until then.
    private var nameUntil: CFTimeInterval = 0
    private var systems: [HeroScene.Lapped: CarSystems] = [:]

    private static let carArea = CGRect(x: 40, y: 206, width: 350, height: 82)
    private static let displayTip = "Speed and gear are from the pole lap. Teams keep the battery to themselves, so it is worked out from speed, throttle and brake." as NSString

    // MARK: The lights

    private var lights = StartLights()
    /// Asked for on another round: first there, then the lights
    private var wantsPractice = false
    private var gantrySize = SpringValue(0, spring: .gantry)
    private var gantryPress = SpringValue(0, spring: .press)
    private var gantryPresence = SpringValue(1, spring: .hover)

    // MARK: The pointer

    private enum Grip {
        /// Pressed, but it isn't clear yet whether it is a drag
        case undecided(from: CGPoint)
        case rounds(origin: Double, from: Double)
        case ticks
        /// Between the pointer and the car, in laps, and where the car should be
        case car(offset: Double, target: Double)
    }

    private var grip: Grip?
    private var tracker = VelocityTracker()
    private var pointer: CGPoint?

    private var isReduced: Bool { Motion.isReduced }

    init(paddock: Paddock) {
        self.paddock = paddock
        text = NSHostingView(rootView: HeroText(paddock: paddock, state: state))
        controls = HeroControlsHost(rootView: HeroControls(paddock: paddock, state: state))
        super.init(frame: CGRect(origin: .zero, size: HeroLayout.size))
        wantsLayer = true
        layer?.cornerRadius = PanelStyle.innerRadius
        layer?.cornerCurve = .continuous
        layer?.masksToBounds = true

        canvas.layer = CALayer()
        canvas.wantsLayer = true
        for view in [canvas, text, controls] {
            view.frame = bounds
            addSubview(view)
        }
        text.sizingOptions = []
        controls.sizingOptions = []
        controls.rootView.step = { [weak self] in self?.step(by: $0) }
        controls.rootView.goHome = { [weak self] in self?.goHome() }
        controls.rootView.play = { [weak self] in self?.startPractice() }
        controls.rootView.pressLights = { [weak self] isPressed in
            self?.gantryPress.retarget(isPressed ? 1 : 0, spring: isPressed ? .press : .release)
        }
        addToolTip(Self.carArea, owner: self, userData: nil)
        addToolTip(HeroLayout.display, owner: Self.displayTip, userData: nil)
    }

    required init?(coder: NSCoder) { nil }

    override var isFlipped: Bool { true }

    /// For the large car
    @objc func view(_ view: NSView, stringForToolTip tag: NSView.ToolTipTag, point: NSPoint, userData data: UnsafeMutableRawPointer?) -> String {
        "\(state.car.name), 3D model by \(state.car.author) (CC BY 4.0)\nClick for the next car"
    }

    /// Apart from the buttons everything belongs to the picture.
    override func hitTest(_ point: NSPoint) -> NSView? {
        guard let hit = super.hitTest(point) else { return nil }
        return hit.isDescendant(of: controls) ? hit : self
    }

    // MARK: - Open and closed

    /// The panel is about to open: off we go.
    func start() {
        if scene == nil {
            let scene = HeroScene(scale: window?.backingScaleFactor ?? 2)
            canvas.layer?.addSublayer(scene.root)
            // Whether AppKit has turned the layers upside down already depends on the views around this one.
            if !scene.root.contentsAreFlipped() { scene.root.isGeometryFlipped.toggle() }
            self.scene = scene
        }
        lights.stop()
        state.lights = .off
        gantrySize.place(at: 0)
        gantryPresence.place(at: 1)
        focus.place(at: 0)
        presence.place(at: 1)
        drive = .replay
        push = 0
        rate.place(at: isReduced ? 0 : Self.timeLapse)
        if isReduced { place = -Self.slot }
        wantsPractice = false
        onRoad = [OnRoad(car: state.car, x: SpringValue(0, spring: .arrive))]
        pickUp.place(at: 1)
        carPress.place(at: 0)
        nameUntil = 0
        settle(on: paddock.selected)
        render()

        guard link == nil else { return }
        lastFrame = 0
        let link = displayLink(target: self, selector: #selector(tick))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    func stop() {
        link?.invalidate()
        link = nil
        grip = nil
        swipeOrigin = nil
        pointer = nil
        state.isHovering = false
        state.isAtLights = false
        state.place = nil
    }

    private func settle(on round: Int) {
        revision = paddock.revision
        shownSky = nil
        shownMoment = nil
        bends.removeAll()
        paddock.preparePoleLaps(around: round)
        position.place(at: Double(round))
        // It is just there; nothing on the picture fades from the last round to this one.
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) { state.shown = round }
    }

    // MARK: - Frame by frame

    @objc private func tick(_ link: CADisplayLink) {
        // After a hitch, carry on smoothly instead of jumping ahead.
        let elapsed = lastFrame > 0 ? link.targetTimestamp - lastFrame : link.duration
        lastFrame = link.targetTimestamp
        advance(by: min(max(elapsed, 0.001), 1 / 24), shown: link.targetTimestamp)
        render()
    }

    private func advance(by seconds: Double, shown: CFTimeInterval) {
        if lights.advance(to: shown) { lightsChanged() }

        if revision != paddock.revision { settle(on: paddock.selected) }   // a sync changed the calendar
        position.advance(by: seconds)
        let nearest = nearestRound
        if nearest != state.shown, !paddock.rounds.isEmpty {
            if isReduced { crossFade() }
            state.shown = nearest
            if swipeOrigin != nil || grip != nil { feel(.alignment) }
            if state.isPlaying { endPractice() }
        }
        // The rounds that only fly past don't concern the cards.
        if nearest != paddock.selected, abs(position.velocity) < 2.5, !paddock.rounds.isEmpty {
            paddock.preparePoleLaps(around: nearest)
            paddock.select(nearest)
        }
        let isStaying = abs(position.value - Double(nearest)) < 0.02 && abs(position.velocity) < 0.2
        presence.retarget(isStaying ? 1 : 0)
        presence.advance(by: seconds)
        if wantsPractice, position.isSettled {
            wantsPractice = false
            startPractice()
        }

        advanceCar(by: seconds)
        advanceLargeCar(by: seconds, at: shown)
        updateFocus()
        focus.advance(by: seconds)
        gantrySize.retarget(state.isPlaying ? 1 : 0)
        gantryPresence.retarget(nearest == paddock.home ? 1 : 0)
        gantrySize.advance(by: seconds)
        gantryPress.advance(by: seconds)
        gantryPresence.advance(by: seconds)

        if state.place != nil || focus.target > 0, shown - lastTelemetry > 1 / 15 {
            lastTelemetry = shown
            let reading = focus.target > 0 ? measure() : nil
            if reading != state.place { state.place = reading }
        }
    }

    private func advanceCar(by seconds: Double) {
        rate.advance(by: seconds)
        switch drive {
        case .replay:
            guard let trace else { return }
            place += (trace.pace(at: place) * rate.value + push) * seconds
            push *= exp(-seconds / 0.9)
            if abs(push) < 0.0005 { push = 0 }
        case .held(var spring):
            if case .car(_, let target) = grip {
                // The further away it is, the longer it may take. It drives there, after all.
                let away = min(abs(target - spring.value), 0.5)
                spring.retarget(target, spring: Spring(response: Spring.grab.response + away * 0.7))
            }
            spring.advance(by: seconds, tolerance: 0.00002)
            place = spring.value
            drive = .held(spring)
        case .grid(var spring):
            spring.advance(by: seconds, tolerance: 0.00002)
            place = spring.value
            drive = .grid(spring)
        }
    }

    /// Laps per second on the screen
    private var carVelocity: Double {
        switch drive {
        case .replay: (trace?.pace(at: place) ?? 0) * rate.value + push
        case .held(let spring), .grid(let spring): spring.velocity
        }
    }

    /// The large car does what the small one does at that place of the lap.
    private func advanceLargeCar(by seconds: Double, at time: CFTimeInterval) {
        if onRoad.last?.car != state.car { changeCar(at: time) }
        for index in onRoad.indices { onRoad[index].x.advance(by: seconds, tolerance: 0.05) }
        onRoad.removeAll { $0.car != state.car && $0.x.isSettled }

        let driven = driven, trace = driven?.trace, systems = driven?.systems
        let index = systems?.index(place) ?? 0
        var isWaiting = false
        if case .grid = drive { isWaiting = true }
        pickUp.advance(by: seconds)

        // Metres per second: over the road, and on the lap
        let pace = carVelocity * (driven?.track.line.length ?? 5000) / Self.timeLapse
        let real = trace.map { Lap.value(at: place, in: $0.speed) } ?? 0
        speed.retarget((isWaiting ? abs(pace) : real * pickUp.value) * 3.6)
        speed.advance(by: seconds, tolerance: 0.05)
        way += (1 - exp(-abs(pace) / 45)) * (pace < 0 ? -1 : 1) * 1500 * seconds
        largeCar.wheels = (largeCar.wheels + 24 * tanh(pace / 0.36 / 24) * seconds).truncatingRemainder(dividingBy: 2 * .pi)
        // With Reduce Motion on, nothing moves: it is a photograph of a car at that speed.
        blur = min(max((abs(isReduced && !isWaiting ? real : pace) - 6) / 16, 0), 1)
        largeCar.blur = blur

        let isDriving = !isWaiting && pickUp.value > 0.9
        let isOpen = isDriving && systems?.isOpen[index] ?? false
        wings.retarget(isOpen ? 1 : 0)
        wings.advance(by: seconds)
        largeCar.rearWing = wings.value

        let heat = isDriving ? (systems?.brake[index] ?? 0) * min(real / 60, 1) : 0
        largeCar.heat += (heat - largeCar.heat) * (1 - exp(-seconds / (heat > largeCar.heat ? 0.12 : 0.45)))

        // Whatever it changes to stays for a moment; otherwise nobody could read it.
        let wanted = isWaiting ? .resting : pickUp.value < 0.98 ? .deploying : systems?.flow(at: place) ?? .resting
        if wanted != energy.flow, time - energy.since > 0.3 { energy = (wanted, time) }
        flow.retarget(energy.flow == .deploying ? 1 : energy.flow == .recharging ? -1 : 0)
        flow.advance(by: seconds)
        largeCar.flow = flow.value
        largeCar.phase += (energy.flow == .recharging ? -80 : 80) * (isReduced ? 0 : seconds)
        largeCar.lamp = energy.flow != .recharging ? 0 : isReduced || time.truncatingRemainder(dividingBy: 0.25) < 0.125 ? 1 : 0.1

        // Flat out the cars run so low that they touch the road, wherever it has a bump.
        let bump = HeroArt.random(Int(Lap.wrapped(place) * 70), 9)
        largeCar.isSparking = isDriving && !isReduced && real > 78 && (systems?.brake[index] ?? 0) < 0.1 && bump > 0.55

        largeCar.air = isReduced || isWaiting ? 0 : blur * (pace < 0 ? -1 : 1)
        largeCar.seconds = seconds
        sway.retarget(isDriving && !isReduced ? min(max((trace?.acceleration(at: place) ?? 0) * 0.3, -9), 5) : 0)
        sway.advance(by: seconds, tolerance: 0.05)
        carPress.advance(by: seconds)

        if time - lastDisplay > 1 / 15 {   // more often, and the digits would only flicker
            lastDisplay = time
            display.speed = Int(speed.value.rounded())
        }
        display.gear = isWaiting || pickUp.value < 0.98 ? CarSystems.gear(at: speed.value) : systems?.gear[index] ?? 1
        display.lights = isRevving ? 6 + Int(1.5 * sin(time * 9) + 1.5) : isWaiting ? 0 : Int(((systems?.revs[index] ?? 0) * 15).rounded())
        display.wing = wings.value
        display.charge = systems.map { Lap.value(at: place, in: $0.charge) } ?? 0.5
        display.flow = energy.flow
        display.message = time < nameUntil ? state.car.name : nil
    }

    /// Until the lights go out, the driver keeps the engine at the revs he wants to start with.
    private var isRevving: Bool {
        switch state.lights {
        case .lighting, .holding: true
        default: false
        }
    }

    /// Somebody chose another car: it drives in from behind, and the one that was there drives off.
    private func changeCar(at time: CFTimeInterval) {
        nameUntil = time + 1.8
        guard !isReduced else {
            crossFade()
            onRoad = [OnRoad(car: state.car, x: SpringValue(0, spring: .arrive))]
            return
        }
        for index in onRoad.indices { onRoad[index].x.retarget(Double(HeroLayout.size.width - HeroLayout.car.minX) + 12, spring: .leave) }
        // It may still have been on its way out.
        var next = onRoad.first { $0.car == state.car } ?? OnRoad(car: state.car, x: SpringValue(-Double(HeroLayout.car.maxX) - 12, spring: .arrive))
        next.x.retarget(0, spring: .arrive)
        onRoad.removeAll { $0.car == state.car }
        onRoad.append(next)
    }

    // MARK: - Drawing

    private var nearestRound: Int {
        min(max(Int(position.value.rounded()), 0), max(paddock.rounds.count - 1, 0))
    }

    private func track(_ index: Int) -> Track? {
        guard paddock.rounds.indices.contains(index) else { return nil }
        return Track.named(paddock.rounds[index].race.circuit.circuitId)
    }

    /// The circuit on the screen and the lap that is replayed on it
    private var shownTrack: Track? { track(nearestRound) }
    private var trace: LapTrace? {
        guard let track = shownTrack else { return nil }
        return paddock.poleLap(on: track.info.id)?.trace ?? track.estimate
    }

    /// The same with everything that is worked out from it
    private struct Driven {
        let track: Track
        let trace: LapTrace
        let lap: HeroScene.Lapped
        let rules: CarRules
        let systems: CarSystems
    }

    private var driven: Driven? {
        guard let track = shownTrack, let trace else { return nil }
        let pole = paddock.poleLap(on: track.info.id)
        let lap = HeroScene.Lapped(circuit: track.info.id, year: pole?.year ?? 2026,
                                   source: pole == nil ? .estimate : trace.throttle == nil ? .speeds : .pedals)
        let rules = CarRules(year: lap.year)
        let known = systems[lap] ?? CarSystems(trace: trace, track: track.line, rules: rules, zones: rules == .straightMode ? track.info.straightModeZones : nil)
        systems[lap] = known
        return Driven(track: track, trace: trace, lap: lap, rules: rules, systems: known)
    }

    private func render() {
        guard let scene else { return }
        withoutImplicitAnimations {
            let last = Double(max(paddock.rounds.count - 1, 0))
            let exact = isReduced ? position.value.rounded() : position.value
            let inside = min(max(exact, 0), last)
            let left = Int(inside.rounded(.down)), part = inside - Double(left)
            let nearest = nearestRound
            let distance = exact - Double(nearest)
            /// 1 on a round, 0 half way to the next one
            let closeness = max(0, 1 - abs(distance) * 2.2)

            showSky(scene, left: left, part: part)
            showRoad(scene, left: left, part: part)
            // Past the first and the last round everything gives way a little.
            let overshoot = (exact - inside) * -HeroLayout.pageWidth * 0.4
            scene.shift = overshoot

            // Circuits that only fly past don't get a racing line.
            let visibility = presence.value * max(0, 1 - abs(distance) * 14)
            if visibility > 0, let driven {
                scene.showLap(driven.lap, on: driven.track, trace: driven.trace, zones: driven.systems.zones)
                scene.showCar(state.car, at: place, on: driven.track, visibility: visibility, focus: focus.value,
                              tail: min(max(carVelocity * 1.1, -0.075), 0.075), isOpen: wings.target > 0,
                              paint: energy.flow == .deploying ? EnergyPaint.deploy : energy.flow == .recharging ? EnergyPaint.recharge : state.car.paint)
            } else {
                scene.hideCar()
            }
            showLargeCar(scene)

            showSeason(scene, nearest: nearest, exact: exact, closeness: closeness)
            scene.gantry.show(size: gantrySize.value, press: gantryPress.value, opacity: max(gantryPresence.value, 0))
            scene.gantry.light(state.isPlaying ? lights.lightsOn : daysLit)

            let opacity = pow(closeness, 1.2), place = CGPoint(x: overshoot - distance * 64, y: 0)
            if text.alphaValue != opacity { text.alphaValue = opacity }
            if text.frame.origin != place { text.setFrameOrigin(place) }
        }
    }

    private func showLargeCar(_ scene: HeroScene) {
        for item in onRoad {
            guard let car = scene.road.car(item.car) else { continue }
            let isChosen = item.car == state.car
            car.show(largeCar)
            // On whole pixels it is sharper.
            let x = ((item.x.value + (isChosen ? sway.value : 0)) * 2).rounded() / 2
            car.layer.position = CGPoint(x: HeroLayout.car.minX + x, y: HeroLayout.car.minY)
            let size = isChosen ? 1 - 0.025 * carPress.value : 1, middle = CGPoint(x: HeroLayout.car.width / 2, y: HeroLayout.car.height * 0.94)
            car.layer.setAffineTransform(CGAffineTransform(translationX: middle.x, y: middle.y).scaledBy(x: size, y: size).translatedBy(x: -middle.x, y: -middle.y))
        }
        scene.road.keepOnly(onRoad.map(\.car))
        scene.road.roll(way, blur: blur)
        scene.display.show(display)
    }

    /// The parts of the picture that only change now and then, and what they depend on
    private struct SkyMoment: Equatable { let left: Int, part: Double, time: Double, revision: Int }
    private struct SeasonMoment: Equatable { let nearest: Int, exact: Double, second: Double, isHovering: Bool, revision: Int }
    private var shownSky: SkyMoment?
    private var shownMoment: SeasonMoment?

    private func showSky(_ scene: HeroScene, left: Int, part: Double) {
        // The sun is in no hurry: every twenty seconds is enough.
        let time = (Date().timeIntervalSince1970 / 20).rounded(.down) * 20
        let moment = SkyMoment(left: left, part: part, time: time, revision: revision)
        guard moment != shownSky else { return }
        shownSky = moment
        let now = Date(timeIntervalSince1970: time)
        func sky(_ index: Int) -> Sky {
            guard paddock.rounds.indices.contains(index), let location = paddock.rounds[index].race.circuit.location,
                  let latitude = location.lat.flatMap(Double.init), let longitude = location.long.flatMap(Double.init) else { return .unknown }
            return Sky(sunAltitude: sunAltitude(latitude: latitude, longitude: longitude, at: now))
        }
        let here = sky(left)
        scene.show(part > 0 ? here.mixed(with: sky(left + 1), part) : here)
    }

    private func showRoad(_ scene: HeroScene, left: Int, part: Double) {
        let from = track(left), to = part > 0 ? track(left + 1) : from
        switch (from, to) {
        case (let from?, let to?):
            guard part > 0, from !== to else { return scene.showRoad(from.shape, opacity: 1) }
            let bend = bends[left] ?? TrackBend(from: from.shape, to: to.shape)
            bends[left] = bend
            scene.showRoad(bend.line(at: part, within: HeroLayout.track), opacity: 1)
        case (let from?, nil):
            scene.showRoad(from.shape, opacity: max(0, 1 - part * 2))
        case (nil, let to?):
            scene.showRoad(to.shape, opacity: max(0, part * 2 - 1))
        case (nil, nil):
            scene.showRoad([], opacity: 0)
        }
    }

    private func showSeason(_ scene: HeroScene, nearest: Int, exact: Double, closeness: Double) {
        let moment = SeasonMoment(nearest: nearest, exact: exact, second: Date().timeIntervalSince1970.rounded(.down),
                                  isHovering: state.isHovering, revision: revision)
        guard moment != shownMoment else { return }
        shownMoment = moment
        let rounds = paddock.rounds
        guard rounds.indices.contains(nearest) else {
            scene.showProgress(0, opacity: 0)
            return scene.showTicks(count: 0, position: 0, current: nil, opacity: 0, focus: 0)
        }
        let season = rounds[nearest].race.season
        let first = rounds.firstIndex { $0.race.season == season } ?? 0
        let count = rounds[first...].prefix { $0.race.season == season }.count
        // From one season to the next the ticks change along with the text.
        let isLeaving = exact < Double(first) || exact > Double(first + count - 1)
        scene.showTicks(count: count, position: exact - Double(first), current: paddock.home.map { $0 - first },
                        opacity: isLeaving ? closeness : 1, focus: state.isHovering ? 1 : 0)
        shownSeason = (first, count)

        let sessions = rounds[nearest].race.sessions
        scene.showProgress(HeroText.progress(of: sessions, at: Date()), opacity: closeness)
    }

    /// The rounds that have a tick at the moment
    private var shownSeason = (first: 0, count: 0)

    private var daysLit: Int {
        guard let home = paddock.home else { return 0 }
        return paddock.rounds[home].race.startLights(at: Date())
    }

    private func measure() -> LapPlace? {
        guard let track = shownTrack, let trace else { return nil }
        return LapPlace(time: (trace.time(at: place) * 10).rounded(.down) / 10, corner: paddock.poleLap(on: track.info.id)?.corner(at: place)?.name)
    }

    /// With Reduce Motion on, one round fades into the next.
    private func crossFade() {
        for layer in [canvas.layer, text.layer] {
            let fade = CATransition()
            fade.type = .fade
            fade.duration = 0.2
            layer?.add(fade, forKey: "round")
        }
    }

    private func feel(_ pattern: NSHapticFeedbackManager.FeedbackPattern) {
        NSHapticFeedbackManager.defaultPerformer.perform(pattern, performanceTime: .now)
    }

    // MARK: - From round to round

    private var range: ClosedRange<Double> { 0...Double(max(paddock.rounds.count - 1, 0)) }

    func step(by count: Int) {
        glide(to: Int(position.target.rounded()) + count)
    }

    func goHome() {
        if let home = paddock.home { glide(to: home) }
    }

    /// - Parameter velocity: rounds per second, from fingers that just let go
    private func glide(to index: Int, velocity: Double? = nil) {
        let target = min(max(Double(index), range.lowerBound), range.upperBound)
        guard !isReduced else { return position.place(at: target) }
        // A long way takes a little longer, but not as much longer as it is.
        let response = Spring.page.response + 0.06 * min(max(abs(target - position.value) - 1, 0), 10)
        let isFlick = abs(velocity ?? 0) > 0.3
        position.retarget(target, spring: Spring(response: response, damping: isFlick ? Spring.pageFlick.damping : 1))
        if let velocity { position.setVelocity(velocity) }
    }

    /// Somebody let go of the rounds: on to where they would coast to.
    private func letGo(velocity: Double, origin: Double) {
        var target = Int((position.value + GesturePhysics.projectedTravel(velocity: velocity)).rounded())
        let started = Int(origin.rounded())
        if target == started, abs(velocity) > 0.5 { target += velocity > 0 ? 1 : -1 }
        glide(to: target, velocity: velocity)
    }

    private func follow(_ raw: Double) {
        position.place(at: GesturePhysics.resisted(raw, in: range))
    }

    override func scrollWheel(with event: NSEvent) {
        guard grip == nil, paddock.rounds.count > 1 else { return }
        switch swipe.handle(SwipeRecognizer.Sample(event)) {
        case .began:
            if state.isPlaying { endPractice() }
            wantsPractice = false
            swipeOrigin = GesturePhysics.unresisted(position.value, in: range)
            position.place(at: position.value)
        case .moved(let distance):
            guard let swipeOrigin else { return }
            follow(swipeOrigin - distance / HeroLayout.pageWidth)
        case .ended(let velocity):
            guard let origin = swipeOrigin else { return }
            swipeOrigin = nil
            letGo(velocity: -velocity / HeroLayout.pageWidth, origin: origin)
        case .stepped(let count):
            step(by: count)
        case nil:
            break
        }
    }

    // MARK: - Pointer

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways], owner: self))
    }

    override func mouseEntered(with event: NSEvent) { mouseMoved(with: event) }

    override func mouseMoved(with event: NSEvent) {
        let point = point(of: event)
        pointer = point
        if !state.isHovering { state.isHovering = true }
        (isAtTrack ? NSCursor.openHand : isAtCar ? .pointingHand : .arrow).set()
    }

    override func mouseExited(with event: NSEvent) {
        pointer = nil
        state.isHovering = false
        if grip == nil { NSCursor.arrow.set() }
    }

    private func point(of event: NSEvent) -> CGPoint { convert(event.locationInWindow, from: nil) }

    private var isAtTrack: Bool {
        guard let pointer, abs(position.value - Double(nearestRound)) < 0.05, let track = shownTrack else { return false }
        return Lap.nearest(to: Vector(pointer), on: track.shape).distance < 14
    }

    private var isAtCar: Bool { !state.isPlaying && pointer.map(Self.carArea.contains) ?? false }

    private func updateFocus() {
        var isFocused = false
        if case .held = drive { isFocused = true }
        if !state.isPlaying, grip == nil, isAtTrack { isFocused = true }
        focus.retarget(isFocused ? 1 : 0)
        if case .replay = drive, !isReduced, !state.isPlaying {
            rate.retarget(isFocused ? Self.slowMotion : Self.timeLapse, spring: .pace)
        }
        let isAtLights = pointer.map { HeroLayout.lights.insetBy(dx: -4, dy: -4).contains($0) } ?? false
        if isAtLights != state.isAtLights { state.isAtLights = isAtLights }
    }

    private var ticksArea: CGRect {
        CGRect(x: HeroLayout.ticksStart - 3, y: HeroLayout.ticksCentre - 10,
               width: CGFloat(shownSeason.count) * HeroLayout.ticksPitch + 4, height: 20)
    }

    override func mouseDown(with event: NSEvent) {
        let point = point(of: event)
        pointer = point
        tracker.reset()
        if state.isPlaying {
            tap(at: event.timestamp, onLights: HeroLayout.largeLights.contains(point))
        } else if ticksArea.contains(point) {
            grip = .ticks
            scrub(to: point, at: event.timestamp)
        } else if !position.isSettled {
            // Caught on the way from one round to the next
            grip = .rounds(origin: GesturePhysics.unresisted(position.value, in: range), from: Double(point.x))
            position.place(at: position.value)
        } else if let track = shownTrack, let car = grab(point, on: track) {
            grip = car
            NSCursor.closedHand.set()
            var spring = SpringValue(place, spring: .grab)
            spring.setVelocity(carVelocity)
            drive = .held(spring)
            push = 0
        } else {
            grip = .undecided(from: point)
            if isAtCar { carPress.retarget(1, spring: .press) }
        }
    }

    /// The car itself is picked up where it is; anywhere else on the road it comes to the pointer.
    private func grab(_ point: CGPoint, on track: Track) -> Grip? {
        let nearest = Lap.nearest(to: Vector(point), on: track.shape)
        let isAtCar = (Lap.point(at: place, on: track.shape) - Vector(point)).length < 14
        guard nearest.distance < 14 || isAtCar else { return nil }
        let here = isAtCar ? Lap.nearest(to: Vector(point), on: track.shape, around: Lap.wrapped(place), reach: 0.05).position : nearest.position
        let away = Lap.distance(from: Lap.wrapped(place), to: here)
        return .car(offset: isAtCar ? away : 0, target: isAtCar ? place : place + away)
    }

    override func mouseDragged(with event: NSEvent) {
        let point = point(of: event)
        pointer = point
        switch grip {
        case .undecided(let from):
            guard hypot(point.x - from.x, point.y - from.y) > 4 else { return }
            carPress.retarget(0, spring: .release)
            grip = .rounds(origin: GesturePhysics.unresisted(position.value, in: range), from: Double(point.x))
        case .rounds(let origin, let from):
            let raw = origin - (Double(point.x) - from) / HeroLayout.pageWidth
            tracker.add(raw, at: event.timestamp)
            follow(raw)
        case .ticks:
            scrub(to: point, at: event.timestamp)
        case .car(let offset, let target):
            guard let track = shownTrack else { return }
            let current = Lap.wrapped(target + offset)
            let nearest = Lap.nearest(to: Vector(point), on: track.shape, around: current).position
            let moved = target + Lap.distance(from: current, to: nearest)
            tracker.add(moved, at: event.timestamp)
            grip = .car(offset: offset, target: moved)
        case nil:
            break
        }
    }

    override func mouseUp(with event: NSEvent) {
        let velocity = tracker.velocity(at: event.timestamp)
        defer { grip = nil }
        switch grip {
        case .rounds(let origin, _):
            letGo(velocity: velocity, origin: origin)
        case .ticks:
            glide(to: Int(position.value.rounded()))
        case .car:
            NSCursor.openHand.set()
            // It goes on as fast as it was thrown, and little by little finds back to its own speed.
            drive = .replay
            rate.place(at: isReduced ? 0 : Self.slowMotion)
            push = min(max(velocity, -0.9), 0.9)
        case .undecided(let from):
            carPress.retarget(0, spring: .release)
            if Self.carArea.contains(from) { chooseCar(1) }
        case nil:
            break
        }
    }

    /// The next one, or the one before
    private func chooseCar(_ steps: Int) { state.car = state.car.next(steps) }

    private func scrub(to point: CGPoint, at time: TimeInterval) {
        let raw = Double(shownSeason.first) + Double((point.x - HeroLayout.ticksStart) / HeroLayout.ticksPitch)
        position.place(at: min(max(raw, Double(shownSeason.first)), Double(shownSeason.first + max(shownSeason.count - 1, 0))))
    }

    // MARK: - Practice start

    func startPractice() {
        guard let home = paddock.home else { return }
        guard nearestRound == home, position.isSettled else {
            wantsPractice = true
            return glide(to: home)
        }
        lights.start(at: CACurrentMediaTime(), hold: .random(in: StartLights.holdRange))
        lightsChanged()
        // Up to the start line, the short way if it is far enough to look like driving
        var grid = place.rounded(.up) - Self.slot
        if grid - place < 0.04 { grid += 1 }
        var spring = SpringValue(place, spring: .toGrid)
        spring.setVelocity(carVelocity)
        spring.retarget(grid)
        drive = .grid(spring)
        push = 0
    }

    private func endPractice() {
        lights.stop()
        lightsChanged()
    }

    private func lightsChanged() {
        let before = state.lights
        state.lights = lights.phase
        switch lights.phase {
        case .lighting(let count) where count > 0: feel(.levelChange)
        case .holding: feel(.levelChange)
        case .off:
            guard before != .off, case .grid = drive else { return }
            launch(Spring(response: 1.1))
        default: break
        }
    }

    private func launch(_ spring: Spring) {
        drive = .replay
        pickUp.place(at: isReduced ? 1 : 0)
        pickUp.retarget(1, spring: Spring(response: spring.response * 1.6))
        rate.place(at: 0)
        rate.retarget(isReduced ? 0 : Self.timeLapse, spring: spring)
    }

    /// A click anywhere in the picture, or the space bar
    private func tap(at time: TimeInterval, onLights: Bool) {
        switch lights.phase {
        case .lighting, .holding, .out:
            lights.press(at: time)
            if case .reacted(let reaction) = lights.phase {
                state.record(reaction)
                launch(Spring(response: 1.4))
            } else if case .grid(var spring) = drive {
                // Jump start: the car lurches over the line.
                spring.retarget(spring.target + Self.slot * 1.6, spring: Spring(response: 0.35, damping: 0.6))
                drive = .grid(spring)
            }
            lightsChanged()
        case .reacted, .jumpStart:
            onLights ? startPractice() : endPractice()
        case .off:
            break
        }
    }

    // MARK: - Keyboard

    /// Returns whether the key was for this part of the panel.
    func handleKey(_ event: NSEvent) -> Bool {
        switch event.keyCode {
        case 49:   // Space
            if event.isARepeat { return true }
            if state.isPlaying { tap(at: event.timestamp, onLights: true) } else { startPractice() }
        case 123, 124:   // left, right
            wantsPractice = false
            step(by: event.keyCode == 123 ? -1 : 1)
        case 125, 126:   // down, up
            guard !state.isPlaying else { return true }
            chooseCar(event.keyCode == 125 ? 1 : -1)
        case 115, 36: goHome()   // Home, Return
        default: return false
        }
        return true
    }

    /// Esc: returns whether there was something to stop.
    func escape() -> Bool {
        guard state.isPlaying else { return false }
        endPractice()
        return true
    }
}
