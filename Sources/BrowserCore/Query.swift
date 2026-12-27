import Foundation

/// What a filter or a search looks for: words of the name, and conditions such as
/// kind:picture  size:>10mb  changed:week  tag:red  in:invoice  in:"two words".
public struct Query: Sendable {
    public enum Key: String, CaseIterable, Sendable { case kind, size, changed, tag, inside = "in" }

    public let names: NameTest
    /// Empty means every kind.
    public let kinds: Set<Kind.Family>
    /// Bytes; only files have a size here.
    public let size: ClosedRange<Int64>?
    /// Seconds since 1970, the end not included.
    public let changed: Range<Int64>?
    /// The beginning of a tag's name, in small letters.
    public let tag: String?
    /// Words that must be in the text of a file.
    public let inside: String?

    public init(_ text: String, now: Date = Date(), calendar: Calendar = .current) {
        var words: [String] = [], kinds: Set<Kind.Family> = [], size: ClosedRange<Int64>?, changed: Range<Int64>?, tag: String?, inside: String?
        for part in Query.parts(text) {
            // One that is only begun looks for nothing yet.
            guard let (key, value) = Query.condition(part) else {
                // What is in quotes is one text, spaces and all.
                if part.count > 1, part.hasPrefix("\""), part.hasSuffix("\"") { words.append(String(part.dropFirst().dropLast())) } else { words += part.split(separator: " ").map(String.init) }
                continue
            }
            if value.isEmpty { continue }
            switch key {
            case .kind:
                let found = Query.kinds(value)
                if found.isEmpty { words.append(part) } else { kinds.formUnion(found) }
            case .size: if let range = Query.size(value) { size = range } else { words.append(part) }
            case .changed: if let range = Query.dates(value, now, calendar) { changed = range } else { words.append(part) }
            case .tag: tag = value.lowercased()
            case .inside: inside = value
            }
        }
        names = NameTest(all: words)
        (self.kinds, self.size, self.changed, self.tag, self.inside) = (kinds, size, changed, tag, inside)
    }

    public var acceptsAll: Bool { names.acceptsAll && !needsFiles && !hasConditions }
    /// Tags and texts have to be read from each file, so only a search looks for them.
    public var needsFiles: Bool { tag != nil || inside != nil }
    /// Conditions besides the name that can be checked without opening a file.
    public var hasConditions: Bool { !kinds.isEmpty || size != nil || changed != nil }

    /// Everything but tags and texts.
    public func accepts(_ listing: Listing, _ i: Int) -> Bool { names.accepts(listing.name(i)) && acceptsConditions(listing, i) }
    func acceptsConditions(_ listing: Listing, _ i: Int) -> Bool {
        let entry = listing.entries[i]
        if let size, entry.flags.contains(.folder) || entry.flags.contains(.linkToFolder) || !size.contains(entry.size) { return false }
        if let changed, !changed.contains(Int64(entry.modified)) { return false }
        return kinds.isEmpty || kinds.contains(Kind.of(listing, i).family)
    }

    // MARK: Reading

    /// The text at its spaces, but what is in quotes stays together.
    static func parts(_ text: String) -> [String] {
        var all: [String] = [], part = "", isQuoted = false
        for c in text {
            // A quote within a word, as for inches, is a sign like any other.
            if c == "\"", isQuoted || part.isEmpty || part.hasSuffix(":") { isQuoted.toggle() }
            if c == " ", !isQuoted { if !part.isEmpty { all.append(part) }; part = "" } else { part.append(c) }
        }
        return part.isEmpty ? all : all + [part]
    }
    static func condition(_ part: String) -> (key: Key, value: String)? {
        guard let colon = part.firstIndex(of: ":"), let key = Key(rawValue: part[..<colon].lowercased()) else { return nil }
        return (key, part[part.index(after: colon)...].replacingOccurrences(of: "\"", with: ""))
    }

    private static let otherWords: [(String, [Kind.Family])] = [
        ("documents", [.pdf, .text, .table, .slides]), ("images", [.picture]), ("photos", [.picture]), ("videos", [.film]), ("movies", [.film]), ("music", [.sound]), ("audio", [.sound]),
        ("applications", [.program]), ("apps", [.program]), ("presentations", [.slides]), ("zip", [.archive]), ("spreadsheets", [.table]),
    ]
    /// Also the beginning of a word, one of several with commas between them, and with an s at the end.
    private static func kinds(_ value: String) -> [Kind.Family] {
        value.lowercased().split(separator: ",").flatMap { word -> [Kind.Family] in
            let all = Kind.Family.allCases.map { ($0.rawValue + "s", [$0]) } + otherWords
            return all.first { $0.0 == word || $0.0.dropLast() == word }?.1 ?? all.first { $0.0.hasPrefix(word) }?.1 ?? []
        }
    }

    /// ">10mb", "<1gb"; without a sign it is "at least".
    private static func size(_ value: String) -> ClosedRange<Int64>? {
        var rest = Substring(value.lowercased())
        let isBelow = rest.hasPrefix("<")
        if isBelow || rest.hasPrefix(">") { rest = rest.dropFirst() }
        let number = rest.prefix { $0.isNumber || $0 == "." || $0 == "," }, unit = rest.dropFirst(number.count)
        let units: [String: Double] = ["": 1, "b": 1, "k": 1e3, "kb": 1e3, "m": 1e6, "mb": 1e6, "g": 1e9, "gb": 1e9, "t": 1e12, "tb": 1e12]
        guard let amount = Double(number.replacingOccurrences(of: ",", with: ".")), let factor = units[String(unit)], amount * factor < 1e18 else { return nil }
        let bytes = Int64(amount * factor)
        return isBelow ? 0...max(0, bytes - 1) : bytes...Int64.max
    }

    /// "today", "week", "2025", "2025-03", "2025-03-24"; with "<" what is older, with ">" all since then.
    private static func dates(_ value: String, _ now: Date, _ calendar: Calendar) -> Range<Int64>? {
        var word = value.lowercased()
        let sign = word.first
        if sign == "<" || sign == ">" { word.removeFirst() }
        func seconds(_ date: Date) -> Int64 { Int64(date.timeIntervalSince1970.rounded(.down)) }
        let today = calendar.startOfDay(for: now)
        func back(_ days: Int) -> Date { calendar.date(byAdding: .day, value: -days, to: today)! }
        var from = today, to = Date(timeIntervalSince1970: 1e11)
        switch word {
        case "today": break
        case "yesterday": (from, to) = (back(1), today)
        case "week": from = back(6)
        case "month": from = back(29)
        case "year": from = back(364)
        default:
            let numbers = word.split(separator: "-", omittingEmptySubsequences: false).map { Int($0) ?? 0 }
            guard (1...3).contains(numbers.count), (1970...9999).contains(numbers[0]), numbers.count < 2 || (1...12).contains(numbers[1]), numbers.count < 3 || (1...31).contains(numbers[2]),
                  let start = calendar.date(from: DateComponents(year: numbers[0], month: numbers.count > 1 ? numbers[1] : 1, day: numbers.count > 2 ? numbers[2] : 1)),
                  let end = calendar.date(byAdding: [.year, .month, .day][numbers.count - 1], value: 1, to: start) else { return nil }
            (from, to) = (start, end)
        }
        switch sign {
        case "<": return 1..<max(2, seconds(from))
        // From the year 5139 on, the beginning lies after the end that stands for "no end".
        case ">": return seconds(from)..<max(seconds(from), Int64(1e11))
        default: return seconds(from)..<seconds(to)
        }
    }

    // MARK: Writing

    /// The value of a condition as it stands in the text.
    public static func value(_ key: Key, in text: String) -> String? { parts(text).compactMap(condition).last { $0.key == key && !$0.value.isEmpty }?.value }

    /// Whether it says "in:", also while the words for it are still missing.
    public static func isInside(_ text: String) -> Bool { parts(text).contains { condition($0)?.key == .inside } }

    /// The same text with another value for one condition; nil takes it out.
    public static func with(_ text: String, _ key: Key, _ value: String?) -> String {
        let rest = parts(text).filter { condition($0)?.key != key }
        return (rest + (value.map { [key.rawValue + ":" + ($0.contains(" ") ? "\"\($0)\"" : $0)] } ?? [])).joined(separator: " ")
    }
    /// Makes the words of the name words inside, or the other way round.
    public static func turned(_ text: String, inside: Bool) -> String {
        let conditions = parts(text).filter { condition($0).map { $0.key != .inside } ?? false }
        let words = parts(text).filter { condition($0) == nil }.joined(separator: " ").replacingOccurrences(of: "\"", with: "")
        if inside { return with(conditions.joined(separator: " "), .inside, [words, value(.inside, in: text) ?? ""].filter { !$0.isEmpty }.joined(separator: " ")) }
        return ([value(.inside, in: text) ?? "", words].filter { !$0.isEmpty } + conditions).joined(separator: " ")
    }
}
