import Foundation

/// Under which headings a folder is shown. Within a group the order stays that of `Sort`.
public enum Grouping: String, CaseIterable, Codable, Sendable {
    case none, kind, changed, size

    /// The headings in the order they are shown, and for each item of `listing` which one it stands under.
    func groups(_ listing: Listing, now: Date = Date(), calendar: Calendar = .current) -> (titles: [String], of: [Int32]) {
        switch self {
        case .none: return ([], [])
        case .kind: return kinds(listing)
        case .changed:
            let steps = Grouping.dates(now, calendar)
            return used(steps.map(\.title), listing.entries.map { e in Int32(e.modified == 0 ? steps.count - 1 : steps.firstIndex { e.modified >= $0.from } ?? steps.count - 1) })
        case .size:
            let steps: [Int64] = [1_000_000_000, 100_000_000, 1_000_000, 1]
            return used(["Folders", "Over 1 GB", "100 MB to 1 GB", "1 MB to 100 MB", "Under 1 MB", "Empty"], listing.entries.map { e in
                e.flags.contains(.folder) || e.flags.contains(.linkToFolder) ? 0 : Int32(1 + (steps.firstIndex { e.size >= $0 } ?? steps.count))
            })
        }
    }

    /// Only the headings that have something under them, and the numbers to go with them.
    private func used(_ titles: [String], _ of: [Int32]) -> (titles: [String], of: [Int32]) {
        var isUsed = [Bool](repeating: false, count: titles.count)
        for group in of { isUsed[Int(group)] = true }
        var number = [Int32](repeating: 0, count: titles.count), kept: [String] = []
        for i in titles.indices where isUsed[i] {
            number[i] = Int32(kept.count)
            kept.append(titles[i])
        }
        return (kept, of.map { number[Int($0)] })
    }

    /// Folders first, then by the alphabet.
    private func kinds(_ listing: Listing) -> (titles: [String], of: [Int32]) {
        var found: [(title: String, isFolder: Bool)] = [], number: [String: Int32] = [:]
        let each = (0..<listing.count).map { i -> Int32 in
            let kind = Kind.of(listing, i)
            if let n = number[kind.name] { return n }
            number[kind.name] = Int32(found.count)
            found.append((Grouping.many(kind.name), kind.family == .folder))
            return Int32(found.count - 1)
        }
        let order = found.indices.sorted { (found[$0].isFolder ? 0 : 1, found[$0].title.lowercased()) < (found[$1].isFolder ? 0 : 1, found[$1].title.lowercased()) }
        var place = [Int32](repeating: 0, count: found.count)
        for (i, old) in order.enumerated() { place[old] = Int32(i) }
        return (order.map { found[$0].title }, each.map { place[Int($0)] })
    }

    /// The word for a kind over several items.
    static func many(_ kind: String) -> String {
        switch kind {
        case "Folder", "Image", "Movie", "PDF", "Text", "Spreadsheet", "Presentation", "Archive", "Disk Image", "Font", "Application", "Executable", "Package", "Broken Link": return kind + "s"
        case "Link to Folder": return "Links to Folders"
        case "File": return "Other files"
        default: return kind.hasSuffix(" file") ? kind + "s" : kind
        }
    }

    private static let months = ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"]

    /// Today, yesterday, the last 7 and 30 days, then the months of this year and the years before. Newest first.
    static func dates(_ now: Date, _ calendar: Calendar) -> [(title: String, from: UInt32)] {
        func seconds(_ date: Date?) -> UInt32 { UInt32(clamping: Int(date?.timeIntervalSince1970 ?? 0)) }
        let today = calendar.startOfDay(for: now)
        func days(_ back: Int) -> UInt32 { seconds(calendar.date(byAdding: .day, value: -back, to: today)) }
        var steps: [(String, UInt32)] = [("Today", days(0)), ("Yesterday", days(1)), ("Last 7 days", days(6)), ("Last 30 days", days(29))]
        let year = calendar.component(.year, from: now)
        func start(_ year: Int, _ month: Int) -> UInt32 { seconds(calendar.date(from: DateComponents(year: year, month: month))) }
        for month in (1...calendar.component(.month, from: now)).reversed() where start(year, month) < days(29) { steps.append((months[month - 1], start(year, month))) }
        for earlier in stride(from: year - 1, through: 1971, by: -1) where start(earlier, 1) < days(29) { steps.append((String(earlier), start(earlier, 1))) }
        steps.append(("Earlier", 0))
        return steps
    }
}
