import SwiftUI

/// The latest session: the first three on their way to the finish line and, in the large card, everybody else below them
struct ResultCard: View {
    let table: ResultTable
    let isOpen: Bool
    /// How often the panel has been opened. Each time the three run to the line once more.
    let openings: Int

    private static let columns = 3
    private static let top: CGFloat = 148
    fileprivate static let arriving = Animation.easeOut(duration: 0.2).delay(0.14)
    fileprivate static let leaving = Animation.easeOut(duration: 0.08)

    var body: some View {
        let others = table.others + (table.fastestLap.map { [$0] } ?? [])
        let perColumn = max((others.count + Self.columns - 1) / Self.columns, 6)
        let pitch = min(ListLayout.pitch, (PanelStyle.stageSize.height - Self.top - 8) / CGFloat(perColumn))
        ZStack(alignment: .topLeading) {
            Color.clear
            ForEach(Array(others.enumerated()), id: \.element.id) { index, row in
                ResultLine(row: row, height: min(ListLayout.rowHeight, pitch - 2))
                    .offset(x: ListLayout.inset + CGFloat(index / perColumn) * ListLayout.columnPitch,
                            y: Self.top + CGFloat(index % perColumn) * pitch)
            }
            .opacity(isOpen ? 1 : 0)
            // They come when the three have made room for them, and are gone before the three come back.
            .animation(isOpen ? Self.arriving : Self.leaving, value: isOpen)
            .accessibilityHidden(!isOpen)
            KeyframeAnimator(initialValue: 1.0, trigger: openings) { progress in
                Sprint(rows: table.podium, lengths: table.sprint, isOpen: isOpen, progress: Motion.isReduced ? 1 : progress)
            } keyframes: { _ in
                MoveKeyframe(0.55)
                LinearKeyframe(0.6, duration: 0.12)
                LinearKeyframe(1, duration: 0.8, timingCurve: .easeOut)
            }
        }
    }
}

/// The first three at the moment the winner crosses the line. How long the others' lines are tells how far behind they
/// were.
private struct Sprint: View {
    let rows: [ResultRow]
    /// Of the lines, 0...1
    let lengths: [Double]
    let isOpen: Bool
    /// 1 when the winner is at the line, less before that
    let progress: Double

    var body: some View {
        let lane = Lane(isOpen: isOpen)
        ZStack(alignment: .topLeading) {
            Checkers(side: lane.square)
                .fill(.strong.opacity(0.82))
                .frame(width: lane.square * 2, height: lane.finishHeight)
                .offset(x: lane.finish, y: 40)
                .accessibilityHidden(true)
            ForEach(Array(zip(rows, lengths).enumerated()), id: \.element.0.id) { index, element in
                let (row, share) = element
                // All of them are equally fast.
                let length = max(lane.length * (share - (1 - progress)), lane.thickness)
                let mark = lane.start + length + lane.gap, rest = mark + lane.logo.width + lane.gap
                ZStack(alignment: .topLeading) {
                    Text(row.position)
                        .font(.system(size: isOpen ? 13 : 11, weight: .bold))
                        .frame(height: 20)
                        .offset(x: 14, y: lane.text - 10)
                    Text(row.name)
                        .font(.system(size: isOpen ? 16 : 13, weight: .semibold))
                        .frame(height: 20)
                        .offset(x: isOpen ? 36 : lane.start, y: lane.text - 10)
                    Text(row.time)
                        .font(.system(size: isOpen ? 13 : 11, weight: isOpen ? .medium : .regular))
                        .monospacedDigit()
                        .foregroundStyle(row.isFastest ? AnyShapeStyle(Color.fastest) : AnyShapeStyle(.soft))
                        .frame(width: 90, height: 20, alignment: .trailing)
                        .offset(x: lane.time - 90, y: lane.text - 10)
                        // Before the finish line in the small card, behind it in the large one, but never across it
                        .id(isOpen)
                        .transition(.asymmetric(insertion: .opacity.animation(ResultCard.arriving),
                                                removal: .opacity.animation(ResultCard.leaving)))
                    Capsule().fill(row.paint.color)
                        .frame(width: length, height: lane.thickness)
                        .offset(x: lane.start, y: lane.line - lane.thickness / 2)
                    // What he still had before him
                    Capsule().fill(.strong.opacity(0.13))
                        .frame(width: max(lane.finish - lane.gap - rest, 0), height: lane.thickness)
                        .offset(x: rest, y: lane.line - lane.thickness / 2)
                    TeamMark(logo: row.logo, paint: row.paint, scale: lane.scale)
                        .offset(x: mark, y: lane.line - lane.logo.height / 2)
                }
                .offset(y: lane.top + CGFloat(index) * lane.pitch)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(row.position), \(row.name), \(row.time)")
            }
        }
        .lineLimit(1)
        .fixedSize()
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

/// Where everything in a lane is. In the small card the name is above the line, in the large one before it.
private struct Lane {
    let isOpen: Bool

    var top: CGFloat { isOpen ? 38 : 37 }
    var pitch: CGFloat { isOpen ? 34 : 47 }
    /// Middle of the text and middle of the line, below the top of the lane
    var text: CGFloat { isOpen ? 16 : 9 }
    var line: CGFloat { isOpen ? 16 : 26 }
    var thickness: CGFloat { isOpen ? 4 : 3 }

    var start: CGFloat { isOpen ? 152 : 29 }
    var finish: CGFloat { isOpen ? 552 : 193 }
    /// Right edge of the times
    var time: CGFloat { isOpen ? PanelStyle.stageSize.width - 14 : finish - 5 }
    /// A square of the finish line
    var square: CGFloat { isOpen ? 4 : 3 }
    var finishHeight: CGFloat { isOpen ? 96 : 129 }

    var scale: CGFloat { isOpen ? 1.5 : 1 }
    var logo: CGSize { CGSize(width: TeamMark.room.width * scale, height: TeamMark.room.height * scale) }
    var gap: CGFloat { isOpen ? 5 : 3 }
    /// Of the winner's line
    var length: CGFloat { finish - gap * 2 - logo.width - start }
}

/// The finish line: two columns of squares
private struct Checkers: Shape {
    var side: CGFloat

    var animatableData: CGFloat {
        get { side }
        set { side = newValue }
    }

    func path(in rect: CGRect) -> Path {
        Path { path in
            for row in 0..<max(Int((rect.height / side).rounded()), 0) {
                path.addRect(CGRect(x: rect.minX + CGFloat(row % 2) * side, y: rect.minY + CGFloat(row) * side, width: side, height: side))
            }
        }
    }
}

private struct ResultLine: View {
    let row: ResultRow
    let height: CGFloat

    var body: some View {
        let isLap = row.position == "FL"
        ZStack(alignment: .leading) {
            if isLap {
                RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color.fastest.opacity(0.18))
            }
            LineStart(position: row.position, isStrong: isLap, logo: row.logo, paint: row.paint)
            HStack(spacing: 6) {
                Text(row.name).fontWeight(.semibold).minimumScaleFactor(0.85)
                Spacer(minLength: 0)
                Text(row.time).foregroundStyle(row.isFastest ? AnyShapeStyle(Color.fastest) : AnyShapeStyle(.soft))
            }
            .padding(.leading, ListLayout.name)
            .padding(.trailing, ListLayout.margin)
        }
        .monospacedDigit()
        .lineLimit(1)
        .frame(width: ListLayout.column, height: height)
        .accessibilityElement(children: .combine)
    }
}
