import Foundation

/// What the app knows about a circuit without asking anyone
struct CircuitInfo: Equatable {
    /// Jolpica's circuitId
    let id: String
    let openF1Key: Int
    let name: String
    let locality: String
    /// Spelt like Jolpica does
    let country: String
    let latitude: Double
    let longitude: Double
    let timeZone: String
    /// Degrees the official map is turned by
    let rotation: Double
    let shape: String

    /// Metres, x to the east and y to the north, from the start line on in racing direction
    var outline: [Vector] {
        shape.split(separator: " ").compactMap { pair in
            let numbers = pair.split(separator: ",").compactMap { Double($0) }
            return numbers.count == 2 ? Vector(numbers[0], numbers[1]) : nil
        }
    }

    /// The circuit the way Jolpica describes it, for races that come from OpenF1
    var asCircuit: Circuit {
        Circuit(circuitId: id, circuitName: name,
                location: Location(locality: locality, country: country, lat: "\(latitude)", long: "\(longitude)"))
    }

    static func == (a: CircuitInfo, b: CircuitInfo) -> Bool { a.id == b.id }
}

enum Circuits {
    private static let byId = Dictionary(uniqueKeysWithValues: table.map { ($0.id, $0) })
    private static let byKey = Dictionary(uniqueKeysWithValues: table.map { ($0.openF1Key, $0) })

    static func named(_ id: String?) -> CircuitInfo? { id.flatMap { byId[$0] } }
    static func withOpenF1Key(_ key: Int?) -> CircuitInfo? { key.flatMap { byKey[$0] } }
}

// MARK: - Which race of the past was at the same place

/// Lowercase letters and digits only, accents removed: "Montréal" → "montreal", "yas_marina" → "yasmarina"
func normalisedName(_ s: String?) -> String {
    (s ?? "").folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
        .lowercased()
        .filter { $0.isLetter || $0.isNumber }
}

/// Is an OpenF1 race at the same circuit as a Jolpica race? Same country (Jolpica's USA / UK / UAE are spelt
/// out in OpenF1) and a circuit or place name that is equal or a prefix of the other ("spa" / "spafrancorchamps").
/// The country alone is never enough, so a new circuit (Madrid) never borrows another's race (Barcelona).
/// Only needed for circuits that aren't in the table; for the others OpenF1's circuit_key settles it.
func sameCircuit(id: String?, locality: String?, country: String?,
                 ofCircuit: String?, ofLocation: String?, ofCountry: String?) -> Bool {
    let aliases = ["usa": "unitedstates", "uk": "unitedkingdom", "uae": "unitedarabemirates"]
    func countryKey(_ s: String?) -> String {
        let key = normalisedName(s)
        return aliases[key] ?? key
    }
    let mineCountry = countryKey(country)
    guard !mineCountry.isEmpty, mineCountry == countryKey(ofCountry) else { return false }
    let mine = [normalisedName(id), normalisedName(locality)].filter { $0.count >= 3 }
    let theirs = [normalisedName(ofCircuit), normalisedName(ofLocation)].filter { $0.count >= 3 }
    return mine.contains { a in theirs.contains { b in a == b || a.hasPrefix(b) || b.hasPrefix(a) } }
}

extension Race {
    func isAtCircuit(of session: OFSession) -> Bool {
        if let info = Circuits.named(circuit.circuitId), let key = session.circuitKey { return info.openF1Key == key }
        return sameCircuit(id: circuit.circuitId, locality: circuit.location?.locality, country: circuit.location?.country,
                           ofCircuit: session.circuitShortName, ofLocation: session.location, ofCountry: session.countryName)
    }
}
