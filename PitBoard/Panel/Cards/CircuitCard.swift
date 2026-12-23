import SwiftUI

/// Facts about the circuit, and the official map of it
struct CircuitCard: View {
    let table: CircuitTable
    let map: CircuitMap?
    let mapError: String?
    let track: Track?
    let pole: PoleLap?
    let isLoading: Bool
    let isOpen: Bool

    private static let smallMap = CGRect(x: 183, y: 12, width: 130, height: 100)
    private static let largeMap = CGRect(x: 214, y: 14, width: 432, height: 290)

    var body: some View {
        let frame = isOpen ? Self.largeMap : Self.smallMap
        ZStack(alignment: .topLeading) {
            Color.clear
            VStack(alignment: .leading, spacing: 2) {
                Text(table.name).font(.system(size: 17, weight: .semibold)).lineLimit(3).fixedSize(horizontal: false, vertical: true)
                Text(table.place).font(.system(size: 12)).foregroundStyle(.soft).lineLimit(1)
            }
            .frame(width: 190, alignment: .leading)
            .offset(x: 14, y: 38)
            .opacity(isOpen ? 1 : 0)
            .accessibilityHidden(!isOpen)

            facts.offset(x: 14, y: isOpen ? 122 : 34)
            picture
                .frame(width: frame.width, height: frame.height)
                .offset(x: frame.minX, y: frame.minY)
            if let mapError, map == nil {
                Text("The official map couldn't be loaded: \(mapError)")
                    .font(.system(size: 11))
                    .foregroundStyle(.soft)
                    .lineLimit(2)
                    .frame(width: 190, alignment: .leading)
                    .offset(x: 14, y: 276)
                    .opacity(isOpen ? 1 : 0)
                    .accessibilityHidden(!isOpen)
            }
        }
        .monospacedDigit()
    }

    private var facts: some View {
        VStack(alignment: .leading, spacing: isOpen ? 16 : 9) {
            HStack(spacing: 16) {
                if let length = table.length { figure(length, "km") }
                if let laps = table.laps { figure("\(laps)", "laps") }
                if isOpen, let turns = pole?.corners?.map(\.number).max() { figure("\(turns)", "turns").transition(.opacity) }
                if table.length == nil && table.laps == nil {
                    Text(isLoading ? "Loading…" : "Not available right now").font(.system(size: 12)).foregroundStyle(.soft)
                }
            }
            .frame(height: 24)
            if let record = table.record {
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 5) {
                        Text(record.time).fontWeight(.semibold)
                        if let holder = record.holder {
                            RoundedRectangle(cornerRadius: 1.5).fill((record.paint ?? .neutral).color).frame(width: 3, height: 12)
                            Text(holder).fontWeight(.semibold)
                        }
                    }
                    Text(verbatim: "Lap record" + (record.year.map { " \($0)" } ?? "")).font(.system(size: 11)).foregroundStyle(.soft)
                }
                .accessibilityElement(children: .combine)
            }
            if isOpen, let pole, let speed = pole.trace.speed.max() {
                VStack(alignment: .leading, spacing: 1) {
                    figure("\(Int((speed * 3.6).rounded()))", "km/h")
                    Text(verbatim: "Top speed, pole lap \(pole.year)").font(.system(size: 11)).foregroundStyle(.soft)
                }
                .transition(.opacity)
                .accessibilityElement(children: .combine)
            }
        }
        .lineLimit(1)
        .fixedSize()
    }

    private func figure(_ value: String, _ unit: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 3) {
            Text(value).font(.system(size: 19, weight: .semibold).width(.expanded))
            Text(unit).font(.system(size: 11)).foregroundStyle(.soft)
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var picture: some View {
        ZStack {
            if let map {
                MapPicture(map: map).transition(.opacity)
            } else if let track {
                // Until the official one is here
                TrackOutline(line: track.line.points)
                    .stroke(.soft, style: StrokeStyle(lineWidth: isOpen ? 5 : 2.5, lineCap: .round, lineJoin: .round))
                    .padding(isOpen ? 30 : 8)
                    .transition(.opacity)
                    .accessibilityHidden(true)
            }
        }
        .animation(.easeOut(duration: 0.25), value: map == nil)
    }
}

private struct MapPicture: View {
    let map: CircuitMap
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let picture = Image(nsImage: map.image).resizable().interpolation(.high).aspectRatio(contentMode: .fit)
        Group {
            if map.isLight == (colorScheme == .light) {
                // White lines on a light panel, or black ones on a dark panel: swap light and dark, but keep the colours.
                picture.colorInvert().hueRotation(.degrees(180))
            } else {
                picture
            }
        }
        .accessibilityLabel("Map of the circuit")
    }
}

/// The circuit as a line, as large as there is room for it
struct TrackOutline: Shape {
    let line: [Vector]

    func path(in rect: CGRect) -> Path {
        let bounds = ClosedLine.bounds(line)
        guard bounds.width > 0, bounds.height > 0 else { return Path() }
        let scale = min(rect.width / bounds.width, rect.height / bounds.height)
        var path = Path()
        path.addLines(line.map {
            CGPoint(x: rect.midX + (CGFloat($0.x) - bounds.midX) * scale, y: rect.midY + (CGFloat($0.y) - bounds.midY) * scale)
        })
        path.closeSubpath()
        return path
    }
}
