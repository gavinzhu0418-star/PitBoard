import AppKit
import Testing
@testable import PitBoard

@Suite struct LogoTests {
    /// Jolpica and OpenF1 have their own names for the teams. Both have to lead to the same logo.
    @Test(arguments: [
        ("mercedes", "Mercedes"), ("ferrari", "Ferrari"), ("red_bull", "Red Bull Racing"), ("mclaren", "McLaren"), ("rb", "Racing Bulls"),
        ("alpine", "Alpine"), ("haas", "Haas F1 Team"), ("audi", "Audi"), ("williams", "Williams"), ("aston_martin", "Aston Martin"),
        ("cadillac", "Cadillac"), ("sauber", "Kick Sauber"),
    ]) func bothSourcesMeanTheSameLogo(constructorId: String, teamName: String) {
        #expect(TeamLogo(constructorId: constructorId, year: 2026) == TeamLogo(teamName: teamName, year: 2026))
    }

    @Test func knowsWhereTheLogoIs() {
        let logo = TeamLogo(constructorId: "red_bull", year: 2027), folder = "https://media.formula1.com/image/upload/common/f1/"
        #expect(logo.address(.white)?.absoluteString == folder + "2027/redbullracing/2027redbullracinglogowhite.webp")
        #expect(logo.address(.color)?.absoluteString == folder + "2027/redbullracing/2027redbullracinglogo.webp")
        // The W of Williams stands upright.
        #expect(TeamLogo(constructorId: "williams", year: 2027).address(.white)?.absoluteString == folder + "2025/williams/2025williamslogowhite.webp")
        #expect(logo.yearBefore == TeamLogo(teamName: "Red Bull Racing", year: 2026))
        #expect(TeamLogo(teamName: nil, year: 2026) == nil)
        #expect(TeamLogo(teamName: " – ", year: 2026) == nil)
        #expect(TeamLogo(teamName: "Audi", year: nil) == nil)
    }

    @Test func allLogosAreEquallyLarge() {
        let room = CGSize(width: 26, height: 18)
        for picture in [CGSize(width: 96, height: 36), CGSize(width: 60, height: 80), CGSize(width: 72, height: 72)] {
            let size = Logo.size(picture, side: 14, room: room)
            #expect(abs(size.width * size.height - 14 * 14) < 0.001)
            #expect(abs(size.width / size.height - picture.width / picture.height) < 0.001)
        }
        // Very wide ones have to be smaller than that.
        let wings = Logo.size(CGSize(width: 96, height: 22), side: 14, room: room)
        #expect(wings.width == 26 && wings.height < 6)
    }

    @Test func aHeavySideMovesTowardsTheMiddle() {
        let room = CGSize(width: 26, height: 18), size = CGSize(width: 16, height: 14)
        #expect(Logo.offset(.zero, size: size, room: room) == .zero)
        let moved = Logo.offset(CGSize(width: 0.1, height: -0.05), size: size, room: room)
        #expect(abs(moved.width + 0.8) < 0.001 && abs(moved.height - 0.35) < 0.001)
        #expect(Logo.offset(CGSize(width: 0.5, height: 0), size: CGSize(width: 24, height: 14), room: room).width == -1)   // no further than there is room
    }

    @Test func darkOnesAreWhiteOnADarkBackground() throws {
        let canvas = Art.canvas(8, 8) { _ in }, image = try #require(canvas)
        func look(_ lightness: Double) -> LogoPicture { LogoPicture(image: image, offset: .zero, lightness: lightness) }
        let black = TeamLogo(constructorId: "audi", year: 2026), bright = TeamLogo(constructorId: "mclaren", year: 2026)
        let shelf = LogoShelf(logos: [black: [.white: look(1), .color: look(0)], bright: [.white: look(1), .color: look(0.6)]])
        #expect(shelf.picture(of: black, isDark: true)?.lightness == 1)
        #expect(shelf.picture(of: black, isDark: false)?.lightness == 0)
        #expect(shelf.picture(of: bright, isDark: true)?.lightness == 0.6)
        #expect(shelf.picture(of: TeamLogo(constructorId: "ferrari", year: 2026), isDark: true) == nil)
    }

    @Test func theEmptyEdgeIsCutOff() throws {
        func file(_ drawing: (CGContext) -> Void) throws -> Data {
            let canvas = Art.canvas(96, 96, drawing), picture = try #require(canvas)
            let data = NSBitmapImageRep(cgImage: picture).representation(using: .png, properties: [:])
            return try #require(data)
        }
        let logo = try file { context in
            context.setFillColor(.white)
            context.fill(CGRect(x: 10, y: 20, width: 50, height: 30))
        }
        let picture = try #require(LogoFiles.picture(logo))
        #expect(picture.image.width == 50 && picture.image.height == 30)
        #expect(abs(picture.offset.width) < 0.001 && abs(picture.offset.height) < 0.001)
        #expect(picture.lightness > 0.99)
        // An L is heavier on its left and at its foot.
        let corner = try file { context in
            context.setFillColor(.white)
            context.fill([CGRect(x: 10, y: 10, width: 10, height: 60), CGRect(x: 10, y: 10, width: 60, height: 10)])
        }
        let shape = try #require(LogoFiles.picture(corner))
        #expect(shape.offset.width < -0.1 && shape.offset.height > 0.1)
        let empty = try file { _ in }
        #expect(LogoFiles.picture(empty) == nil)
        #expect(LogoFiles.picture(Data("no picture".utf8)) == nil)
    }
}
