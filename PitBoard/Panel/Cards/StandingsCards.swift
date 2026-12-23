import SwiftUI

/// Where the lines of the lists are
enum ListLayout {
    static let top: CGFloat = 36
    static let pitch: CGFloat = 27
    static let rowHeight: CGFloat = 25
    static let inset: CGFloat = 8
    static let column: CGFloat = 204
    static let columnPitch: CGFloat = 220
    /// Between the edge of a line and what is in it; so it is level with the title of the card
    static let margin: CGFloat = 6
    /// Left edge of the names in a line
    static let name: CGFloat = 57
    /// Lines that fit into a small card
    static let few = 5
}

struct DriversCard: View {
    let rows: [StandingRow]
    let isOpen: Bool

    var body: some View {
        let most = max(rows.first?.points ?? 0, 1)
        let perColumn = max(Int((Double(rows.count) / 3).rounded(.up)), 10)
        // More than thirty drivers have never been in one season, but if they were, they would move closer together.
        let pitch = min(ListLayout.pitch, (PanelStyle.stageSize.height - ListLayout.top - 8) / CGFloat(perColumn))
        ZStack(alignment: .topLeading) {
            Color.clear
            ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                StandingLine(row: row, share: row.points / most, width: isOpen ? ListLayout.column : Card.drivers.frame.width - ListLayout.inset * 2)
                    .offset(x: ListLayout.inset + CGFloat(index / perColumn) * ListLayout.columnPitch,
                            y: ListLayout.top + CGFloat(index % perColumn) * pitch)
                    .opacity(isOpen || index < ListLayout.few ? 1 : 0)
                    .accessibilityHidden(!isOpen && index >= ListLayout.few)
            }
        }
    }
}

struct TeamsCard: View {
    let rows: [StandingRow]
    let isOpen: Bool

    var body: some View {
        let most = max(rows.first?.points ?? 0, 1)
        let pitch = isOpen ? min(ListLayout.pitch, (PanelStyle.stageSize.height - ListLayout.top - 6) / CGFloat(max(rows.count, 1))) : ListLayout.pitch
        ZStack(alignment: .topLeading) {
            Color.clear
            ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                StandingLine(row: row, share: row.points / most,
                             width: isOpen ? PanelStyle.stageSize.width - ListLayout.inset * 2 : Card.teams.frame.width - ListLayout.inset * 2,
                             height: min(ListLayout.rowHeight, pitch - 2), showsDetail: isOpen)
                    .offset(x: ListLayout.inset, y: ListLayout.top + CGFloat(index) * pitch)
                    .opacity(isOpen || index < ListLayout.few ? 1 : 0)
                    .accessibilityHidden(!isOpen && index >= ListLayout.few)
            }
        }
    }
}

/// A driver or a team. The bar below the name is as long as the points go, compared with the leader's.
private struct StandingLine: View {
    let row: StandingRow
    let share: Double
    let width: CGFloat
    var height = ListLayout.rowHeight
    var showsDetail = false

    var body: some View {
        let bar = width - ListLayout.name - ListLayout.margin
        ZStack(alignment: .topLeading) {
            Color.clear
            LineStart(position: row.position, isStrong: row.isDecided, logo: row.logo, paint: row.paint).frame(height: height)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Text(row.name).fontWeight(.semibold).minimumScaleFactor(0.8)
                    Spacer(minLength: 0)
                    Text(row.pointsText).fontWeight(.medium).fixedSize()
                }
                .frame(width: bar, height: 16)
                .overlay(alignment: .leading) {
                    Text(row.detail)
                        .font(.system(size: 12))
                        .foregroundStyle(.soft)
                        .fixedSize()
                        .offset(x: 170 - ListLayout.name)
                        .opacity(showsDetail ? 1 : 0)
                        .accessibilityHidden(!showsDetail)
                }
                ZStack(alignment: .leading) {
                    Capsule().fill(.strong.opacity(0.13))
                    Capsule().fill(row.paint.color).frame(width: share > 0 ? max(bar * share, 3) : 0)
                }
                .frame(width: bar, height: 3)
                .accessibilityHidden(true)
            }
            .offset(x: ListLayout.name, y: (height - 21) / 2)
        }
        .monospacedDigit()
        .lineLimit(1)
        .frame(width: width, height: height)
        .accessibilityElement(children: .combine)
    }
}

/// The place and the logo, which every line of a list begins with. One of the first three stands out as soon as nobody can
/// take the place from them any more.
struct LineStart: View {
    let position: String
    var isStrong = false
    let logo: TeamLogo?
    let paint: Paint

    var body: some View {
        HStack(spacing: 0) {
            Text(position)
                .font(.system(size: 11, weight: isStrong ? .bold : .medium))
                .foregroundStyle(isStrong ? .strong : .soft)
                .frame(width: 20, alignment: .leading)
            TeamMark(logo: logo, paint: paint)
        }
        .padding(.leading, ListLayout.margin)
    }
}
