import SwiftUI

extension EnvironmentValues {
    @Entry var logoShelf = LogoShelf()
}

/// A team's logo, with nothing around it. It is there as soon as it has been loaded; until then its place stays empty.
struct Logo: View {
    let logo: TeamLogo?
    /// The side of a square that would be as large as the logo. So wide ones and tall ones look equally large.
    let side: CGFloat
    /// The place it has
    let room: CGSize

    @Environment(\.logoShelf) private var shelf
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        ZStack {
            if let logo, let picture = shelf.picture(of: logo, isDark: colorScheme == .dark) {
                let size = Self.size(CGSize(width: picture.image.width, height: picture.image.height), side: side, room: room)
                Image(decorative: picture.image, scale: 1)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: size.width, height: size.height)
                    .offset(Self.offset(picture.offset, size: size, room: room))
                    .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.25), value: shelf)
        .frame(width: room.width, height: room.height)
        .accessibilityHidden(true)
    }

    static func size(_ picture: CGSize, side: CGFloat, room: CGSize) -> CGSize {
        let width = max(picture.width, 1), height = max(picture.height, 1)
        let scale = min(side / (width * height).squareRoot(), room.width / width, room.height / height)
        return CGSize(width: width * scale, height: height * scale)
    }

    /// Halfway to where the middle of its weight would be in the middle, as far as there is room
    static func offset(_ weight: CGSize, size: CGSize, room: CGSize) -> CGSize {
        func part(_ weight: CGFloat, _ size: CGFloat, _ room: CGFloat) -> CGFloat {
            let free = max(room - size, 0) / 2
            return min(max(-weight * size / 2, -free), free)
        }
        return CGSize(width: part(weight.width, size.width, room.width), height: part(weight.height, size.height, room.height))
    }
}

/// The logo in a line of a list. A dot in the team's colour takes its place while it isn't there.
struct TeamMark: View {
    let logo: TeamLogo?
    let paint: Paint
    var scale: CGFloat = 1

    static let room = CGSize(width: 25, height: 17)

    @Environment(\.logoShelf) private var shelf

    var body: some View {
        Logo(logo: logo, side: 14.5 * scale, room: CGSize(width: Self.room.width * scale, height: Self.room.height * scale))
            .background {
                if logo.map({ shelf.logos[$0] == nil }) ?? true { Circle().fill(paint.color).frame(width: 7, height: 7) }
            }
            .accessibilityHidden(true)
    }
}
