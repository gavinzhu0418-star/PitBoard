import SwiftUI

/// The buttons on the picture. They stay where they are while the rounds go by.
struct HeroControls: View {
    let paddock: Paddock
    let state: HeroState
    var step: (Int) -> Void = { _ in }
    var goHome: () -> Void = {}
    var play: () -> Void = {}
    var pressLights: (Bool) -> Void = { _ in }

    /// The panel only gets the clicks that hit one of these.
    static func arrow(_ direction: Int, ticks: Int) -> CGRect {
        let x = direction < 0 ? HeroLayout.ticksStart - 21 : HeroLayout.ticksStart + CGFloat(ticks) * HeroLayout.ticksPitch + 1
        return CGRect(x: x, y: HeroLayout.ticksCentre - 10, width: 18, height: 20)
    }

    /// Where the dot of a car can be pressed
    static func dot(_ index: Int) -> CGRect {
        let height = HeroLayout.picker.height / CGFloat(TeamCar.allCases.count)
        return CGRect(x: HeroLayout.picker.minX, y: HeroLayout.picker.minY + CGFloat(index) * height, width: HeroLayout.picker.width, height: height)
    }

    static let homeButton = CGRect(x: HeroLayout.margin, y: HeroLayout.lights.minY, width: 120, height: HeroLayout.lights.height)

    /// During a practice start a click anywhere is a reaction, so there is nothing else to press.
    private var isPointed: Bool { state.isHovering && !state.isPlaying }

    var isAway: Bool { paddock.home != nil && state.shown != paddock.home }
    var round: Round? { paddock.rounds.indices.contains(state.shown) ? paddock.rounds[state.shown] : nil }

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.clear
            if let round, paddock.rounds.count > 1 {
                arrow(-1, "chevron.left", "Previous round", ticks: round.total, isEnabled: state.shown > 0)
                arrow(1, "chevron.right", "Next round", ticks: round.total, isEnabled: state.shown < paddock.rounds.count - 1)
            }
            if let home = paddock.home, state.shown != home {
                Button(action: goHome) {
                    HStack(spacing: 4) {
                        if home < state.shown { Image(systemName: "chevron.left") }
                        Text(paddock.current == nil ? "Last race" : "Next race")
                        if home > state.shown { Image(systemName: "chevron.right") }
                    }
                    .font(.system(size: 11, weight: .semibold))
                    .padding(.horizontal, 10)
                    .frame(height: Self.homeButton.height)
                }
                .buttonStyle(CapsuleStyle())
                .offset(x: Self.homeButton.minX, y: Self.homeButton.minY)
                .transition(.opacity)
            } else if paddock.home != nil, !state.isPlaying {
                Button("Practice start", action: play)
                    .buttonStyle(LightsStyle(pressChanged: pressLights))
                    .frame(width: HeroLayout.lights.width, height: HeroLayout.lights.height)
                    .offset(x: HeroLayout.lights.minX, y: HeroLayout.lights.minY)
            }
            ForEach(Array(TeamCar.allCases.enumerated()), id: \.element) { index, car in
                let area = Self.dot(index)
                Button(car.name) { state.car = car }
                    .buttonStyle(CarDotStyle(paint: car.paint, isChosen: state.car == car))
                    .frame(width: area.width, height: area.height)
                    .offset(x: area.minX, y: area.minY)
                    .help(car.name)
                    .accessibilityAddTraits(state.car == car ? .isSelected : [])
            }
        }
        .animation(.easeOut(duration: 0.16), value: isAway)
        .frame(width: HeroLayout.size.width, height: HeroLayout.size.height)
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
        .ignoresSafeArea()
    }

    private func arrow(_ direction: Int, _ symbol: String, _ name: String, ticks: Int, isEnabled: Bool) -> some View {
        let area = Self.arrow(direction, ticks: ticks)
        return Button { step(direction) } label: {
            Image(systemName: symbol).font(.system(size: 10, weight: .bold)).frame(width: area.width, height: area.height)
        }
        .buttonStyle(ArrowStyle())
        .disabled(!isEnabled)
        .opacity(isPointed ? 1 : 0)
        .animation(.easeOut(duration: 0.16), value: isPointed)
        .offset(x: area.minX, y: area.minY)
        .accessibilityLabel(name)
    }
}

/// Lets everything through that isn't meant for a button, so that the picture underneath can be moved.
final class HeroControlsHost: NSHostingView<HeroControls> {
    override func hitTest(_ point: NSPoint) -> NSView? {
        let place = superview.map { convert(point, from: $0) } ?? point
        let controls = rootView
        guard let round = controls.round, !controls.state.isPlaying else { return nil }
        var areas = [HeroLayout.lights.insetBy(dx: -2, dy: -2)]
        if controls.isAway { areas = [HeroControls.homeButton] }
        areas.append(HeroLayout.picker)
        if controls.paddock.rounds.count > 1 { areas += [-1, 1].map { HeroControls.arrow($0, ticks: round.total) } }
        guard areas.contains(where: { $0.contains(isFlipped ? place : CGPoint(x: place.x, y: bounds.height - place.y)) }) else { return nil }
        return super.hitTest(point)
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Tells its content whether the pointer is on it. (A button style can't keep that itself.)
struct Hovering<Content: View>: View {
    @ViewBuilder let content: (Bool) -> Content
    @State private var isHovered = false

    var body: some View {
        content(isHovered).onHover { isHovered = $0 }
    }
}

private struct ArrowStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        let isPressed = configuration.isPressed
        Hovering { isHovered in
            configuration.label
                .foregroundStyle(.white.opacity(isEnabled ? (isHovered || isPressed ? 1 : 0.7) : 0.22))
                .background(.white.opacity(isEnabled ? (isPressed ? 0.24 : isHovered ? 0.14 : 0) : 0), in: .rect(cornerRadius: 6))
                .scaleEffect(isPressed ? 0.92 : 1)
                .animation(Animation(isPressed ? .press : .release), value: isPressed)
                .contentShape(.rect)
        }
    }
}

/// A car in its team's colour; a ring around the one on the road
private struct CarDotStyle: ButtonStyle {
    let paint: Paint
    let isChosen: Bool

    func makeBody(configuration: Configuration) -> some View {
        let isPressed = configuration.isPressed
        Hovering { isHovered in
            ZStack {
                Circle().fill(paint.color).frame(width: 6.5, height: 6.5)
                Circle().strokeBorder(.white, lineWidth: 1.4)
                    .frame(width: 11.5, height: 11.5)
                    .opacity(isChosen ? 1 : isHovered ? 0.5 : 0)
                    .scaleEffect(isChosen || isHovered ? 1 : 0.5)
            }
            .scaleEffect(isPressed ? 0.82 : 1)
            .animation(Animation(isPressed ? .press : .release), value: isPressed)
            .animation(Animation(.hover), value: isChosen)
            .animation(.easeOut(duration: 0.12), value: isHovered)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(.rect)
        }
    }
}

private struct CapsuleStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        let isPressed = configuration.isPressed
        Hovering { isHovered in
            configuration.label
                .background(.white.opacity(isPressed ? 0.34 : isHovered ? 0.27 : 0.2), in: .capsule)
                .scaleEffect(isPressed ? 0.96 : 1)
                .animation(Animation(isPressed ? .press : .release), value: isPressed)
                .contentShape(.capsule)
        }
    }
}

/// The lights themselves are drawn by the picture; this is only where they can be pressed.
private struct LightsStyle: ButtonStyle {
    let pressChanged: (Bool) -> Void

    func makeBody(configuration: Configuration) -> some View {
        Color.clear
            .contentShape(.rect(cornerRadius: 11))
            .onChange(of: configuration.isPressed) { _, isPressed in pressChanged(isPressed) }
    }
}
