import Foundation

/// Changes one value in the text of config.toml and leaves everything else exactly as it is: comments, order, unknown lines.
public enum ConfigEdit {
    /// The text is written in a way that this can't change without risk, such as { … } on one line.
    public struct NotPossible: Error, Equatable { public let line: Int }

    /// `name` in [section] becomes `value`, written as in the file. nil takes it out, so that the usual value counts again.
    /// Throws Mistakes if the text can't be read.
    public static func set(_ text: String, _ section: String, _ name: String, to value: String?) throws -> String {
        let hasMark = text.hasPrefix("\u{FEFF}"), original = Array(hasMark ? String(text.dropFirst()) : text), old = characters(text)
        var chars = old
        let key = section + "." + name, before: (values: [String: TOMLValue], places: TOMLParser.Places)
        do { before = try TOMLParser.places(chars) } catch let error as TOMLError { throw Mistakes(error) }

        func lineStart(_ i: Int) -> Int { (chars[..<i].lastIndex(of: "\n") ?? -1) + 1 }
        func lineEnd(_ i: Int) -> Int { chars[i...].firstIndex(of: "\n") ?? chars.count }
        func isBlank(_ range: Range<Int>) -> Bool { chars[range].allSatisfy { $0 == " " || $0 == "\t" } }
        let known = before.places.keys[key]?.key ?? before.places.keys[section]?.key ?? 0
        let refusal = NotPossible(line: chars[..<known].filter { $0 == "\n" }.count + 1)

        func insert(_ line: String) {
            guard let i = before.places.sections.firstIndex(where: { $0.name == section }) else {
                while let last = chars.last, last.isWhitespace { chars.removeLast() }
                chars += Array((chars.isEmpty ? "" : "\n\n") + "[\(section)]\n\(line)\n")
                return
            }
            // Under the line that shows its usual value, or else under the last setting of its section.
            let sections = before.places.sections, head = sections[i].end, end = i + 1 < sections.count ? lineStart(sections[i + 1].end) : chars.count
            var at = lineEnd(head)
            for place in before.places.keys.values where place.key > head && place.key < end { at = max(at, lineEnd(place.value.upperBound)) }
            var here = lineEnd(head)
            while here + 1 < end {
                let next = here + 1
                here = lineEnd(next)
                guard chars[next] == "#" else { continue }
                let shown = String(chars[next..<here]).drop { $0 == "#" || $0 == " " }
                if shown.hasPrefix(name), shown.dropFirst(name.count).drop(while: { $0 == " " }).hasPrefix("=") { at = here; break }
            }
            chars.insert(contentsOf: Array("\n" + line), at: at)
        }

        if let place = before.places.keys[key] {
            if let value {
                chars.replaceSubrange(place.value, with: Array(value))
            } else {
                let start = lineStart(place.key), end = lineEnd(place.value.upperBound)
                guard isBlank(start..<place.key) else { throw refusal }
                if isBlank(place.value.upperBound..<end) {
                    chars.removeSubrange(start..<min(chars.count, end + 1))
                } else {
                    // Somebody wrote a note behind it, so the line stays and is only switched off.
                    let lines = String(chars[start..<end]).split(separator: "\n", omittingEmptySubsequences: false).map { "# " + $0 }
                    chars.replaceSubrange(start..<end, with: Array(lines.joined(separator: "\n")))
                }
            }
        } else if let value { insert("\(name) = \(value)") } else if before.values[section]?[name] != nil { throw refusal } else { return text }

        // Nothing but this one value may be different now.
        guard let after = try? TOMLParser.places(chars).values, let expected = changed(before.values, section.split(separator: ".").map(String.init) + [name], value), clean(after) == clean(expected)
        else { throw refusal }
        // All that is not touched keeps the ends of its lines, also where they are mixed. Each of them is one character.
        let same = zip(old, chars).prefix { $0 == $1 }.count, rest = zip(old[same...].reversed(), chars[same...].reversed()).prefix { $0 == $1 }.count
        let isWindows = original.first { $0.isNewline } == "\r\n"
        let changed = chars[same..<(chars.count - rest)].map { $0 == "\n" && isWindows ? "\r\n" : $0 }
        return (hasMark ? "\u{FEFF}" : "") + String(original[..<same] + changed + original[(old.count - rest)...])
    }

    /// The value as it is written there, for taking a change back; nil if it isn't.
    public static func value(_ text: String, _ section: String, _ name: String) -> String? {
        let chars = characters(text)
        return (try? TOMLParser.places(chars))?.places.keys[section + "." + name].map { String(chars[$0.value]) }
    }

    /// Without the mark that some editors put at the beginning, and with the same line ends everywhere.
    private static func characters(_ text: String) -> [Character] {
        Array((text.hasPrefix("\u{FEFF}") ? String(text.dropFirst()) : text).replacingOccurrences(of: "\r\n", with: "\n"))
    }

    private static func changed(_ table: [String: TOMLValue], _ path: [String], _ value: String?) -> [String: TOMLValue]? {
        var table = table
        guard let first = path.first else { return nil }
        if path.count == 1 {
            guard let value else { table[first] = nil; return table }
            guard let read = try? TOMLParser.parse("x = " + value).values["x"] else { return nil }
            table[first] = read
            return table
        }
        guard let inner = table[first] == nil ? [:] : table[first]?.table, let new = changed(inner, Array(path.dropFirst()), value) else { return nil }
        table[first] = .table(new)
        return table
    }
    /// An empty section says the same as none.
    private static func clean(_ table: [String: TOMLValue]) -> [String: TOMLValue] {
        table.compactMapValues { value in
            guard let inner = value.table else { return value }
            let rest = clean(inner)
            return rest.isEmpty ? nil : .table(rest)
        }
    }
}
