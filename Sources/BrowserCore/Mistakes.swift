/// What is wrong in a settings file, in the order of its lines.
public struct Mistakes: Error, Equatable, CustomStringConvertible {
    public struct Mistake: Equatable, Sendable { public let line: Int, message: String }
    public let all: [Mistake]

    /// nil without any mistake.
    init?(_ found: [(key: String, message: String)], lines: [String: Int]) {
        guard !found.isEmpty else { return nil }
        all = found.map { Mistake(line: Mistakes.line(of: $0.key, lines), message: $0.message) }
            .sorted { ($0.line, $0.message) < ($1.line, $1.message) }
    }

    public init(_ error: TOMLError) { all = [Mistake(line: error.line, message: error.message)] }

    /// One line for the window: the first mistake and how many more there are.
    public var description: String {
        "line \(all[0].line): \(all[0].message)" + (all.count > 1 ? " (and \(all.count - 1) more)" : "")
    }

    /// A key inside { … } has no line of its own; the one it stands in has.
    private static func line(of key: String, _ lines: [String: Int]) -> Int {
        var key = Substring(key)
        while true {
            if let line = lines[String(key)] { return line }
            guard let dot = key.lastIndex(of: ".") else { return 1 }
            key = key[..<dot]
        }
    }
}

/// Finds the name that was probably meant.
enum Nearest {
    static func hint(_ word: String, _ names: [String]) -> String {
        let best = names.map { ($0, distance(word, $0)) }.min { $0.1 < $1.1 }
        guard let best, best.1 <= max(2, word.count / 3) else { return "" }
        return ". Did you mean \"\(best.0)\"?"
    }

    private static func distance(_ a: String, _ b: String) -> Int {
        let a = Array(a), b = Array(b)
        var row = Array(0...b.count)
        for i in a.indices {
            var corner = row[0]
            row[0] = i + 1
            for j in b.indices {
                let change = corner + (a[i] == b[j] ? 0 : 1)
                corner = row[j + 1]
                row[j + 1] = min(change, row[j] + 1, corner + 1)
            }
        }
        return row[b.count]
    }
}
