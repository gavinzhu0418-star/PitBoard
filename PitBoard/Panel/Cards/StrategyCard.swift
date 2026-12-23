import SwiftUI

/// What the first three did with their tyres in the last race here, and which tyres there are this time
struct StrategyCard: View {
    let table: StrategyTable
    /// The round isn't over yet, so its tyres are still of interest
    let isAhead: Bool
    let isLoading: Bool
    let isOpen: Bool

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.clear
            ForEach(Array(table.lines.enumerated()), id: \.element.id) { index, line in
                StintRow(line: line, laps: table.laps, isOpen: isOpen)
                    .offset(x: 14, y: isOpen ? 40 + CGFloat(index) * 66 : 36 + CGFloat(index) * 26)
            }
            if table.lines.isEmpty {
                CardNote(table.isKnown ? "No race here in recent years" : isLoading ? "Loading…" : "Not available right now")
                    .frame(height: isOpen ? 220 : nil)
            }
            if isAhead || !table.compounds.isEmpty || table.lapLimit != nil {
                Weekend(table: table)
                    .offset(x: 14, y: 246)
                    .opacity(isOpen ? 1 : 0)
                    .accessibilityHidden(!isOpen)
            }
        }
        .overlay(alignment: .topTrailing) {
            CompactTyres(table: table)
                .padding(.trailing, 14)
                .frame(height: 34)
                .opacity(isOpen ? 0 : 1)
                .accessibilityHidden(isOpen)
        }
    }
}

/// One driver's race: a tyre where he put it on, a line in its colour for as long as he drove on it
private struct StintRow: View {
    let line: StrategyLine
    let laps: Int
    let isOpen: Bool

    var body: some View {
        let start: CGFloat = isOpen ? 128 : 54
        let width = (isOpen ? PanelStyle.stageSize.width : Card.strategy.frame.width) - 28 - start
        let middle: CGFloat = isOpen ? 23 : 10
        ZStack(alignment: .topLeading) {
            Color.clear
            HStack(spacing: 0) {
                Text("\(line.position)")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.soft)
                    .frame(width: 15, alignment: .leading)
                Text(line.code).fontWeight(.semibold)
            }
            .frame(height: 20)
            .offset(y: middle - 10)
            Text(line.pits)
                .font(.system(size: 11))
                .foregroundStyle(.soft)
                .offset(x: 15, y: middle + 10)
                .opacity(isOpen ? 1 : 0)
            ForEach(Array(line.stints.enumerated()), id: \.offset) { index, stint in
                let from = width * CGFloat(stint.from - 1) / CGFloat(max(laps, 1))
                let to = width * CGFloat(stint.to) / CGFloat(max(laps, 1))
                StintPart(stint: stint, width: to - from, isLast: index == line.stints.count - 1, isOpen: isOpen)
                    .offset(x: start + from, y: middle - 23)
            }
        }
        .monospacedDigit()
        .lineLimit(1)
        .frame(width: (isOpen ? PanelStyle.stageSize.width : Card.strategy.frame.width) - 28, height: isOpen ? 56 : 20, alignment: .topLeading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(line.position), \(line.code): \(words)")
    }

    private var words: String {
        line.stints.map { "\(Compound($0.compound)?.name ?? "unknown tyre") from lap \($0.from) to \($0.to)" }.joined(separator: ", ")
    }
}

private struct StintPart: View {
    let stint: StintSpan
    let width: CGFloat
    let isLast: Bool
    let isOpen: Bool

    var body: some View {
        let compound = Compound(stint.compound)
        let tyre: CGFloat = isOpen ? 27 : 18
        let thickness: CGFloat = isOpen ? 5 : 4
        let count = stint.to - stint.from + 1
        ZStack(alignment: .topLeading) {
            Color.clear
            Capsule()
                .fill((compound?.color ?? .gray).opacity(0.85))
                .frame(width: max(width - tyre / 2 - (isLast ? 0 : 3), 0), height: thickness)
                .offset(x: tyre / 2, y: 23 - thickness / 2)
            TyreIcon(compound: compound, size: tyre)
                .offset(y: 23 - tyre / 2)
            // Only where there is room for it
            if width > tyre + 52 {
                Group {
                    Text(compound?.name ?? "Unknown").fontWeight(.medium).offset(y: 5)
                    Text(count == 1 ? "1 lap" : "\(count) laps").foregroundStyle(.soft).offset(y: 28)
                }
                .font(.system(size: 11))
                .fixedSize()
                .offset(x: tyre + 5)
                .opacity(isOpen ? 1 : 0)
            }
        }
        .frame(width: max(width, 0), height: 46, alignment: .topLeading)
    }
}

/// A tyre from the side, with the ring that tells its compound
struct TyreIcon: View {
    let compound: Compound?
    let size: CGFloat

    var body: some View {
        Picture(image: Painted.tyre.image(compound?.paint ?? .neutral), height: size)
            .accessibilityHidden(true)
    }
}

/// In the title of the small card: this weekend's compounds once they are known, before that the length of the race
private struct CompactTyres: View {
    let table: StrategyTable

    var body: some View {
        HStack(spacing: 7) {
            if table.compounds.isEmpty {
                if table.laps > 0 { Text("\(table.laps) laps").foregroundStyle(.faint) }
            } else {
                ForEach(Array(zip(Compound.weekend, table.compounds).enumerated()), id: \.offset) { _, tyre in
                    HStack(spacing: 3) {
                        TyreIcon(compound: tyre.0, size: 13)
                        Text("C\(tyre.1)").foregroundStyle(.soft)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(tyre.0.name): C\(tyre.1)")
                }
            }
            if let limit = table.lapLimit { Text("max \(limit) laps").foregroundStyle(.soft) }
        }
        .font(.system(size: 11, weight: .medium))
        .monospacedDigit()
        .fixedSize()
    }
}

private struct Weekend: View {
    let table: StrategyTable

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("This year").font(.system(size: 11, weight: .semibold)).foregroundStyle(.soft)
            HStack(spacing: 24) {
                if table.compounds.isEmpty {
                    Text("Pirelli names the tyres for this round in race week.").font(.system(size: 12)).foregroundStyle(.soft)
                } else {
                    ForEach(Array(zip(Compound.weekend, table.compounds).enumerated()), id: \.offset) { _, tyre in
                        HStack(spacing: 7) {
                            TyreIcon(compound: tyre.0, size: 27)
                            VStack(alignment: .leading, spacing: 0) {
                                Text("C\(tyre.1)").fontWeight(.semibold)
                                Text(tyre.0.name).font(.system(size: 11)).foregroundStyle(.soft)
                            }
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
                if let limit = table.lapLimit {
                    Text("At most \(limit) laps per set").font(.system(size: 12)).foregroundStyle(.soft)
                }
            }
            .frame(height: 30)
        }
    }
}
