import Foundation

/// A team's logo in one season, by the name formula1.com has given its files
struct TeamLogo: Hashable {
    /// "redbullracing"
    let team: String
    let year: Int

    /// Every logo is there twice.
    enum Look: String, CaseIterable {
        case white = "logowhite"
        /// In the team's own colours; for some teams that is black.
        case color = "logo"
    }

    /// - Parameter teamName: the way OpenF1 writes it: "Red Bull Racing"
    init?(teamName: String?, year: Int?) {
        guard let teamName, let year else { return nil }
        let letters = teamName.lowercased().unicodeScalars.filter(CharacterSet.alphanumerics.contains)
        guard !letters.isEmpty else { return nil }
        self.init(team: String(letters), year: year)
    }

    /// - Parameter constructorId: the way Jolpica writes it: "red_bull"
    init(constructorId: String, year: Int) {
        let names = ["red_bull": "redbullracing", "rb": "racingbulls", "haas": "haasf1team", "sauber": "kicksauber"]
        self.init(team: names[constructorId] ?? constructorId.replacingOccurrences(of: "_", with: ""), year: year)
    }

    private init(team: String, year: Int) {
        self.team = team
        self.year = year
    }

    /// In 2026 Williams went over to a W that leans forwards. Among the others it looks crooked, so the upright one stays.
    private var fileYear: Int { team == "williams" ? min(year, 2025) : year }

    /// "2026-ferrari-logowhite"
    func fileName(_ look: Look) -> String { "\(fileYear)-\(team)-\(look.rawValue)" }

    func address(_ look: Look) -> URL? {
        URL(string: "https://media.formula1.com/image/upload/common/f1/\(fileYear)/\(team)/\(fileYear)\(team)\(look.rawValue).webp")
    }

    /// Until a new season's logos are there, last year's will do.
    var yearBefore: TeamLogo { TeamLogo(team: team, year: year - 1) }
}
