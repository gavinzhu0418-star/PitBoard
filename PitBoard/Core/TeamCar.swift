import Foundation

/// The cars to choose from. They are real ones, from 2023; NOTICE.md says who modelled them.
enum TeamCar: String, CaseIterable {
    case ferrari, mercedes, redbull, mclaren

    /// By Jolpica's names of the teams: "red_bull"
    init?(constructorId: String) {
        self.init(rawValue: constructorId.replacingOccurrences(of: "_", with: ""))
    }

    var team: String {
        switch self {
        case .ferrari: "Ferrari"
        case .mercedes: "Mercedes"
        case .redbull: "Red Bull"
        case .mclaren: "McLaren"
        }
    }

    var model: String {
        switch self {
        case .ferrari: "SF-23"
        case .mercedes: "W14"
        case .redbull: "RB19"
        case .mclaren: "MCL60"
        }
    }

    var name: String { "\(team) \(model)" }

    /// Who made the 3D model
    var author: String { self == .mercedes ? "3dblender_1" : "Redgrund" }

    var paint: Paint {
        switch self {
        case .ferrari: Paint(0xED1131)
        case .mercedes: Paint(0x27F4D2)
        case .redbull: Paint(0x3B6BFF)
        case .mclaren: Paint(0xFF8000)
        }
    }

    /// The one after it, or so many further on; after the last one comes the first.
    func next(_ steps: Int = 1) -> TeamCar {
        let all = Self.allCases
        let index = (all.firstIndex(of: self)! + steps) % all.count
        return all[index < 0 ? index + all.count : index]
    }
}
