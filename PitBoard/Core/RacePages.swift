import Foundation

// The pages of formula1.com are prose, so every parser is strict: when it isn't sure it returns nil and the line is
// hidden.

/// Capture groups of the first match ("" for a group that took no part), or nil when nothing matches
func captures(_ pattern: String, in text: String) -> [String]? {
    guard let regex = try? NSRegularExpression(pattern: pattern),
          let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else { return nil }
    return (0..<match.numberOfRanges).map { index in
        Range(match.range(at: index), in: text).map { String(text[$0]) } ?? ""
    }
}

/// &amp; &quot; &#39; &nbsp; &#233; &#xE9; …
func decodeEntities(_ s: String) -> String {
    guard s.contains("&"),
          let regex = try? NSRegularExpression(pattern: "&(#[xX][0-9a-fA-F]+|#[0-9]+|[a-zA-Z]+);") else { return s }
    let named = ["amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": " "]
    var result = ""
    var last = s.startIndex
    for match in regex.matches(in: s, range: NSRange(s.startIndex..., in: s)) {
        guard let whole = Range(match.range, in: s), let nameRange = Range(match.range(at: 1), in: s) else { continue }
        let name = String(s[nameRange])
        let replacement: String?
        if name.hasPrefix("#x") || name.hasPrefix("#X") {
            replacement = UInt32(name.dropFirst(2), radix: 16).flatMap { Unicode.Scalar($0) }.map { String(Character($0)) }
        } else if name.hasPrefix("#") {
            replacement = UInt32(name.dropFirst(), radix: 10).flatMap { Unicode.Scalar($0) }.map { String(Character($0)) }
        } else {
            replacement = named[name]
        }
        result += s[last..<whole.lowerBound]
        result += replacement ?? String(s[whole])
        last = whole.upperBound
    }
    result += s[last...]
    return result
}

/// A page's visible text: scripts and styles dropped, every tag turned into a line break, entities decoded
func plainText(_ html: String) -> String {
    var s = html.replacingOccurrences(of: #"<(script|style)\b[\s\S]*?</\1\s*>"#, with: " ",
                                      options: [.regularExpression, .caseInsensitive])
    s = s.replacingOccurrences(of: #"<[^>]*>"#, with: "\n", options: .regularExpression)
    s = decodeEntities(s)
    s = s.replacingOccurrences(of: #"[ \t\r\f\x{0B}\x{A0}]+"#, with: " ", options: .regularExpression)
    s = s.replacingOccurrences(of: #" *\n\s*"#, with: "\n", options: .regularExpression)
    return s.trimmingCharacters(in: .whitespacesAndNewlines)
}

/// The "Circuit" box of a formula1.com race page
struct CircuitFacts: Codable, Equatable {
    var length: String?       // "5.419 km"
    var laps: Int?
    var recordTime: String?   // "1:22.384"
    var recordName: String?   // "Lando Norris"
    var recordYear: Int?
}

func parseCircuitFacts(_ text: String) -> CircuitFacts? {
    let length = captures(#"Circuit Length\D{0,40}?(\d+(?:\.\d+)?)\s*km"#, in: text)
    // The number has to follow at once: next year's pages have the label but no number yet, and the next digits on
    // them belong to the lap record
    let laps = captures(#"Number of Laps[\s:]{0,40}(\d{2,3})\b"#, in: text)
    let record = captures(#"Fastest lap time\D{0,40}?(\d+:\d{2}\.\d{3})\s*([^()\d][^()]{0,60}?)\s*\((\d{4})\)"#, in: text)
    guard length != nil || laps != nil || record != nil else { return nil }
    var facts = CircuitFacts()
    if let length = length { facts.length = length[1] + " km" }
    if let laps = laps { facts.laps = Int(laps[1]) }
    if let record = record {
        facts.recordTime = record[1]
        facts.recordName = record[2].split(whereSeparator: \.isWhitespace).joined(separator: " ")
        facts.recordYear = Int(record[3])
    }
    return facts
}

/// Pirelli's three compounds for the weekend from the "What tyres will…" article: the first three different
/// C numbers that appear within 300 characters of each other, hardest (lowest number) first
func parseCompounds(_ text: String) -> [Int]? {
    guard let regex = try? NSRegularExpression(pattern: #"\bC([0-6])\b"#) else { return nil }
    let ns = text as NSString
    var found: [(position: Int, number: Int)] = []
    for match in regex.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
        if let number = Int(ns.substring(with: match.range(at: 1))) { found.append((match.range.location, number)) }
    }
    for (index, first) in found.enumerated() {
        var seen: [Int] = []
        for item in found[index...] {
            if item.position - first.position > 300 { break }
            if !seen.contains(item.number) {
                seen.append(item.number)
                if seen.count == 3 { return seen.sorted() }
            }
        }
    }
    return nil
}

/// [1, 2, 3] → ["C1 H", "C2 M", "C3 S"] (hard, medium, soft)
func compoundLabels(_ numbers: [Int]) -> [String] {
    zip(numbers, ["H", "M", "S"]).map { "C\($0) \($1)" }
}

/// A per-set lap limit ("a maximum stint length of 27 laps", "27-lap tyre limit", "…-27-lap-limit-…")
func parseLapLimit(_ text: String) -> Int? {
    let match = captures(#"(?i)maximum (?:stint length )?of (\d{2}) laps"#, in: text)
        ?? captures(#"(?i)(\d{2})[- ]lap[- ](?:tyres?[- ])?limit"#, in: text)
    return match.flatMap { Int($0[1]) }
}

/// Every formula1.com article link in a page or feed, made absolute
func articleLinks(in html: String) -> [String] {
    let text = html.replacingOccurrences(of: "\\/", with: "/")
    guard let regex = try? NSRegularExpression(pattern: #"(?:https://www\.formula1\.com)?/en/latest/article/[A-Za-z0-9._-]+"#)
    else { return [] }
    let ns = text as NSString
    return regex.matches(in: text, range: NSRange(location: 0, length: ns.length)).map { match in
        let link = ns.substring(with: match.range)
        return link.hasPrefix("https://") ? link : "https://www.formula1.com" + link
    }
}

/// The part of an article slug that names the race: "Qatar Grand Prix" → "qatar",
/// "Bahrain Grand Prix in Malaysia" → "bahrain" (formula1.com cuts long slugs short: "…-2026-australian-grand.<id>")
func raceKey(_ raceName: String) -> String {
    let head = raceName.range(of: " Grand Prix").map { String(raceName[..<$0.lowerBound]) } ?? raceName
    return urlSlug(head)
}

/// This race's "What tyres will the teams and drivers have for the <season> <race>" article; links to other
/// races' articles (a race page or the feed can carry them) are ignored
func tyreArticleURL(in html: String, season: Int, raceKey: String) -> URL? {
    let link = articleLinks(in: html).first { $0.contains("/what-tyres-will") && $0.contains("-\(season)-\(raceKey)") }
    return link.flatMap { URL(string: $0) }
}

/// A lap limit named in one of this race's article links, e.g. …/explained-why-theres-a-27-lap-limit-on-tyres-for-the-qatar-grand-prix
func lapLimitFromLinks(in html: String, raceKey: String) -> Int? {
    for link in articleLinks(in: html) where link.contains(raceKey) {
        if let limit = parseLapLimit(link) { return limit }
    }
    return nil
}
