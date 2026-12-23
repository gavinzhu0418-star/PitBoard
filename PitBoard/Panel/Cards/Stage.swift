import Observation
import SwiftUI

/// The cards below the picture
enum Card: CaseIterable {
    case result, drivers, teams, strategy, circuit

    var frame: CGRect {
        switch self {
        case .result: CGRect(x: 0, y: 0, width: 213, height: 184)
        case .drivers: CGRect(x: 223, y: 0, width: 214, height: 184)
        case .teams: CGRect(x: 447, y: 0, width: 213, height: 184)
        case .strategy: CGRect(x: 0, y: 194, width: 325, height: 124)
        case .circuit: CGRect(x: 335, y: 194, width: 325, height: 124)
        }
    }
}

@MainActor
@Observable
final class StageState {
    /// The card that has taken all the room
    private(set) var open: Card?
    /// It stays in front of the others until it is back in its place.
    private(set) var front: Card?
    /// How often the panel has been opened
    private(set) var openings = 0

    func toggle(_ card: Card) { open == card ? close() : show(card) }

    func show(_ card: Card) {
        move(.grow) {
            open = card
            front = card
        }
    }

    func close() {
        move(.shrink) { open = nil }
    }

    func reset() {
        open = nil
        front = nil
        openings += 1
    }

    private func move(_ spring: Spring, _ change: () -> Void) {
        withAnimation(Motion.isReduced ? nil : Animation(spring), change)
    }
}

/// Five cards. A click on one lets it grow, from where it is, until it takes all the room and shows everything it has;
/// another click sends it back to its place.
struct Stage: View {
    let paddock: Paddock
    let state: StageState

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.clear
            ForEach(Card.allCases, id: \.self) { card in
                let isOpen = state.open == card
                let isHidden = state.open != nil && !isOpen
                let frame = isOpen ? CGRect(origin: .zero, size: PanelStyle.stageSize) : card.frame
                CardShell(card: card, isOpen: isOpen, title: title(card), toggle: { state.toggle(card) }) {
                    content(card, isOpen: isOpen)
                }
                .frame(width: frame.width, height: frame.height)
                .scaleEffect(isHidden ? 0.97 : 1)
                .opacity(isHidden ? 0 : 1)
                // Out of the way at once, and back only when the large card has left
                .animation(isHidden ? .easeOut(duration: 0.08) : .easeOut(duration: 0.2).delay(0.08), value: isHidden)
                .offset(x: frame.minX, y: frame.minY)
                .allowsHitTesting(!isHidden)
                .accessibilityHidden(isHidden)
                .zIndex(state.front == card ? 1 : 0)
            }
        }
        .frame(width: PanelStyle.stageSize.width, height: PanelStyle.stageSize.height)
    }

    private func title(_ card: Card) -> CardTitle {
        switch card {
        case .result:
            CardTitle(paddock.resultTable?.title ?? "Latest session")
        case .drivers:
            CardTitle("Drivers", detail: paddock.standingsTable?.title)
        case .teams:
            CardTitle("Constructors", detail: paddock.standingsTable?.title)
        case .strategy:
            CardTitle(paddock.strategyTable.title)
        case .circuit:
            CardTitle("Circuit")
        }
    }

    @ViewBuilder
    private func content(_ card: Card, isOpen: Bool) -> some View {
        switch card {
        case .result:
            if let table = paddock.resultTable, !table.rows.isEmpty {
                ResultCard(table: table, isOpen: isOpen, openings: state.openings)
            } else {
                CardNote(paddock.isSyncing ? "Loading…" : paddock.boardError.map { "Couldn't load the results: \($0)" } ?? "No results yet")
            }
        case .drivers:
            if let table = paddock.standingsTable {
                DriversCard(rows: table.drivers, isOpen: isOpen)
            } else {
                CardNote(paddock.isSyncing ? "Loading…" : "No standings yet")
            }
        case .teams:
            if let table = paddock.standingsTable {
                TeamsCard(rows: table.teams, isOpen: isOpen)
            } else {
                CardNote(paddock.isSyncing ? "Loading…" : "No standings yet")
            }
        case .strategy:
            StrategyCard(table: paddock.strategyTable, isAhead: (paddock.round?.race.finishedBy ?? .distantPast) > Date(),
                         isLoading: isLoading, isOpen: isOpen)
                .animation(.smooth(duration: 0.3), value: paddock.strategyTable)
        case .circuit:
            if let round = paddock.round, let table = paddock.circuitTable {
                CircuitCard(table: table, map: paddock.maps[round.id], mapError: paddock.mapErrors[round.id],
                            track: Track.named(round.race.circuit.circuitId), pole: paddock.poleLap(on: round.race.circuit.circuitId),
                            isLoading: isLoading, isOpen: isOpen)
            } else {
                CardNote(paddock.isSyncing ? "Loading…" : "Not available right now")
            }
        }
    }

    private var isLoading: Bool { paddock.loading != nil && paddock.loading == paddock.round?.id }
}

// MARK: - What all cards have in common

struct CardTitle {
    let text: String
    let detail: String?

    init(_ text: String, detail: String? = nil) {
        self.text = text
        self.detail = detail
    }
}

private struct CardShell<Content: View>: View {
    let card: Card
    let isOpen: Bool
    let title: CardTitle
    let toggle: () -> Void
    @ViewBuilder let content: Content

    @State private var isHovered = false
    @State private var isPressed = false

    var body: some View {
        ZStack(alignment: .topLeading) {
            Button(action: toggle) { Color.clear }
                .buttonStyle(CardStyle(pressChanged: { isPressed = $0 }))
                .accessibilityLabel(isOpen ? "Close \(title.text)" : "\(title.text), show everything")
            Group {
                content
                HStack(spacing: 6) {
                    Text(title.text)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.soft)
                        .accessibilityAddTraits(.isHeader)
                    if isOpen, let detail = title.detail { Text(detail).foregroundStyle(.faint).transition(.opacity) }
                    Spacer(minLength: 6)
                    ZStack(alignment: .trailing) {
                        if !isOpen, let detail = title.detail { Text(detail).foregroundStyle(.faint).transition(.opacity) }
                        Image(systemName: "xmark")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(isHovered ? .strong : .soft)
                            .opacity(isOpen ? 1 : 0)
                            .accessibilityHidden(true)
                    }
                }
                .font(.system(size: 11, weight: .medium))
                .lineLimit(1)
                .padding(.horizontal, 14)
                .frame(height: 34)
            }
            .allowsHitTesting(false)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background { CardGround(isLit: isHovered && !isOpen) }
        .clipShape(.rect(cornerRadius: PanelStyle.innerRadius, style: .continuous))
        .scaleEffect(isPressed ? 0.985 : 1)
        .animation(Animation(isPressed ? .press : .release), value: isPressed)
        .animation(.easeOut(duration: 0.12), value: isHovered)
        .onHover { isHovered = $0 }
    }
}

/// A little darker than the glass around it, or lighter in light mode: enough to read text on it, whatever is behind the
/// panel, and still as clear as glass
private struct CardGround: View {
    let isLit: Bool

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: PanelStyle.innerRadius, style: .continuous)
        let isDark = colorScheme == .dark
        shape.fill((isDark ? Color.black : .white).opacity(isDark ? 0.16 : 0.34))
        shape.fill(.white.opacity(isLit ? (isDark ? 0.07 : 0.26) : 0))
        if contrast == .increased {
            shape.strokeBorder((isDark ? Color.white : .black).opacity(0.4), lineWidth: 1)
        } else {
            shape.strokeBorder(.white.opacity(isDark ? 0.07 : 0.36), lineWidth: 0.5)
        }
    }
}

private struct CardStyle: ButtonStyle {
    let pressChanged: (Bool) -> Void

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .contentShape(.rect)
            .onChange(of: configuration.isPressed) { _, isPressed in pressChanged(isPressed) }
    }
}

/// Why there is nothing to see
struct CardNote: View {
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(.system(size: 12))
            .foregroundStyle(.soft)
            .multilineTextAlignment(.center)
            .lineLimit(4)
            .padding(.horizontal, 16)
            .padding(.top, 20)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
