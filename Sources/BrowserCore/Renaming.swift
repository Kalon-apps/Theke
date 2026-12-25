import Foundation

/// What "Rename many" would call each item. No windows and no disk here.
public struct RenameRule: Equatable, Sendable {
    public enum Way: CaseIterable, Sendable { case replace, add, number, letters, date }
    public enum Letters: CaseIterable, Sendable { case lower, upper, words }
    public var way = Way.replace
    public var find = "", with = ""
    /// `find` is a regular expression, and `$1` in `with` is what its first brackets found.
    public var isPattern = false
    public var added = ""
    /// Instead of the old name, before the number; empty keeps the old name.
    public var base = ""
    public var start = 1, width = 1
    /// Whether what is added, the number or the date goes before the name.
    public var isBefore = false
    public var letters = Letters.lower
    public var changesEnding = false
    public init() {}

    public struct Item: Sendable {
        public let name: String, ending: String
        /// Seconds since 1970; 0 means unknown.
        public let changed: UInt32
        public init(name: String, ending: String, changed: UInt32) { (self.name, self.ending, self.changed) = (name, ending, changed) }
    }
    public struct Row: Equatable, Sendable {
        public let old: String, new: String
        public var problem: String?
        public init(old: String, new: String, problem: String? = nil) { (self.old, self.new, self.problem) = (old, new, problem) }
        public var isChanged: Bool { !old.utf8.elementsEqual(new.utf8) }
    }
    public struct Preview: Equatable, Sendable {
        public var rows: [Row] = []
        /// What is wrong with the rule itself.
        public var mistake: String?
        public var changes = 0, problems = 0
        public var isReady: Bool { mistake == nil && problems == 0 && changes > 0 }
        public init() {}
    }

    /// `others` are the names in the folder that are not renamed. `check` says what is wrong with a new name. `goOn` is asked while a pattern is looked for.
    public func preview(_ items: [Item], others: [String], ignoresCase: Bool, goOn: () -> Bool = { true }, check: (_ new: String, _ old: String) -> String?) -> Preview {
        var preview = Preview(), pattern: NSRegularExpression?
        if way == .replace, isPattern, !find.isEmpty {
            pattern = try? NSRegularExpression(pattern: find)
            if pattern == nil { preview.mistake = "The regular expression is incomplete" }
        }
        // Some patterns would try for hours.
        let end = DispatchTime.now() + 2
        func isInTime() -> Bool { goOn() && DispatchTime.now() < end }
        preview.rows = items.enumerated().map { i, item in
            let whole = changesEnding || item.ending.isEmpty
            let part = whole ? item.name : String(item.name.dropLast(item.ending.count))
            var isLate = false
            let new = preview.mistake == nil ? changed(part, item, i, pattern, isInTime, &isLate) : nil
            if isLate { preview.mistake = "The regular expression takes too long" }
            guard let new else { return Row(old: item.name, new: item.name, problem: way == .date && item.changed == 0 ? "its date is unknown" : nil) }
            return Row(old: item.name, new: whole ? new : new + item.ending)
        }
        func key(_ name: String) -> String { ignoresCase ? name.precomposedStringWithCanonicalMapping.lowercased() : name.precomposedStringWithCanonicalMapping }
        let taken = Set(others.map(key)), keys = preview.rows.map { key($0.new) }
        let wanted = keys.reduce(into: [String: Int]()) { $0[$1, default: 0] += 1 }
        for (i, row) in preview.rows.enumerated() {
            if row.isChanged {
                preview.changes += 1
                preview.rows[i].problem = check(row.new, row.old) ?? (wanted[keys[i]]! > 1 ? "another item would get the same name" : taken.contains(keys[i]) ? "the name is taken" : nil)
            }
            if preview.rows[i].problem != nil { preview.problems += 1 }
        }
        return preview
    }

    /// The new form of the part that may change. Nil if it stays as it is.
    private func changed(_ part: String, _ item: Item, _ index: Int, _ pattern: NSRegularExpression?, _ isInTime: () -> Bool, _ isLate: inout Bool) -> String? {
        func placed(_ addition: String, to name: String) -> String { isBefore ? addition + " " + name : name + " " + addition }
        switch way {
        case .replace:
            guard !find.isEmpty else { return nil }
            guard let pattern else { return part.replacingOccurrences(of: find, with: with) }
            var new = "", from = 0, gaveUp = false
            let whole = part as NSString
            pattern.enumerateMatches(in: part, options: .reportProgress, range: NSRange(location: 0, length: whole.length)) { match, flags, stop in
                if let match {
                    new += whole.substring(with: NSRange(location: from, length: match.range.location - from)) + pattern.replacementString(for: match, in: part, offset: 0, template: with)
                    from = match.range.upperBound
                }
                if flags.contains(.internalError) || !isInTime() { gaveUp = true; stop.pointee = true }
            }
            isLate = gaveUp
            return gaveUp ? nil : new + whole.substring(from: from)
        case .add: return added.isEmpty ? nil : isBefore ? added + part : part + added
        case .number:
            var number = String(start + index)
            number = String(repeating: "0", count: max(0, width - number.count)) + number
            return placed(number, to: base.isEmpty ? part : base)
        case .letters:
            switch letters {
            case .lower: return part.lowercased()
            case .upper: return part.uppercased()
            case .words: return part.capitalized
            }
        case .date: return item.changed == 0 ? nil : placed(String(Wording(dates: .iso).date(item.changed, now: 0).prefix(10)), to: part)
        }
    }
}
