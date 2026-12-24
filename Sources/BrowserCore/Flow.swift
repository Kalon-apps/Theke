import CoreGraphics

/// Where the items of a list or grid stand: in lines of `across`, and if they are grouped, each group
/// begins a new line below its heading. Without groups every question is answered by one division.
public struct Flow: Equatable, Sendable {
    public let count: Int
    public let across: Int
    public let line: CGFloat
    public let heading: CGFloat
    public let top: CGFloat
    /// The first item of each group; empty without groups.
    public let starts: [Int]
    /// The lines that come before each group.
    private let before: [Int]
    public let lines: Int

    public init(count: Int, across: Int = 1, line: CGFloat, top: CGFloat = 0, starts: [Int] = [], heading: CGFloat = 0) {
        let across = max(1, across), starts = starts.filter { $0 < count }
        var before: [Int] = [], lines = 0
        before.reserveCapacity(starts.count)
        for (i, start) in starts.enumerated() {
            before.append(lines)
            lines += ((i + 1 < starts.count ? starts[i + 1] : count) - start + across - 1) / across
        }
        if starts.isEmpty { lines = (count + across - 1) / across }
        (self.count, self.across, self.line, self.top, self.starts, self.heading, self.before, self.lines) = (count, across, line, top, starts, heading, before, lines)
    }

    public var height: CGFloat { top + CGFloat(lines) * line + CGFloat(starts.count) * heading }

    /// The group an item is in; 0 without groups.
    public func group(of item: Int) -> Int { max(0, Flow.last(starts.count) { starts[$0] <= item }) }
    private func start(_ group: Int) -> Int { starts.isEmpty ? 0 : starts[group] }
    private func end(_ group: Int) -> Int { group + 1 < starts.count ? starts[group + 1] : count }
    private func linesBefore(_ group: Int) -> Int { starts.isEmpty ? 0 : before[group] }

    public func column(of item: Int) -> Int { (item - start(group(of: item))) % across }
    public func lineNumber(of item: Int) -> Int { let g = group(of: item); return linesBefore(g) + (item - start(g)) / across }
    /// The upper edge of the item's line.
    public func y(of item: Int) -> CGFloat { top + CGFloat(lineNumber(of: item)) * line + CGFloat(starts.isEmpty ? 0 : group(of: item) + 1) * heading }
    /// The upper edge of the heading of a group.
    public func headingY(_ group: Int) -> CGFloat { top + CGFloat(before[group]) * line + CGFloat(group) * heading }

    /// The item at this height in this column.
    public func item(column: Int, y: CGFloat) -> Int? {
        guard count > 0, column >= 0, column < across, y >= top else { return nil }
        let g = max(0, Flow.last(starts.count) { headingY($0) <= y })
        let below = y - (starts.isEmpty ? top : headingY(g) + heading)
        guard below >= 0 else { return nil }
        let item = start(g) + whole(below) * across + column
        return item < end(g) ? item : nil
    }

    /// How many lines fit into a height. A view that was taken out of its window tells heights without an end.
    private func whole(_ height: CGFloat) -> Int {
        let number = height / line
        return number.isNaN ? 0 : Int(max(0, min(number, CGFloat(count))))
    }

    /// All items whose lines are seen between these two heights.
    public func items(from: CGFloat, to: CGFloat) -> Range<Int> {
        guard count > 0, to >= top, to >= from else { return 0..<0 }
        func edge(_ y: CGFloat, _ isLast: Bool) -> Int {
            let g = max(0, Flow.last(starts.count) { headingY($0) <= y })
            let below = y - (starts.isEmpty ? top : headingY(g) + heading)
            // In a heading: the group above has ended, this one has not begun.
            if below < 0 { return start(g) }
            let first = start(g) + whole(below) * across
            return min(end(g), isLast ? first + across : first)
        }
        let first = min(count, max(0, edge(max(from, top), false))), last = min(count, edge(to, true))
        return first..<max(first, last)
    }

    /// The item `lines` lines further down, or up if negative, in the same column or else the last one of its line.
    public func step(from item: Int, lines step: Int) -> Int {
        guard count > 0 else { return 0 }
        let item = min(max(0, item), count - 1), now = lineNumber(of: item), to = min(max(0, now + step), lines - 1)
        guard to != now else { return item }
        let g = max(0, Flow.last(starts.count) { before[$0] <= to }), first = start(g) + (to - linesBefore(g)) * across
        return min(first + column(of: item), end(g) - 1)
    }

    /// The last of `count` numbers for which something is so, when it is so for all before it; -1 if for none.
    private static func last(_ count: Int, _ isSo: (Int) -> Bool) -> Int {
        var low = 0, high = count
        while low < high {
            let middle = (low + high) / 2
            if isSo(middle) { low = middle + 1 } else { high = middle }
        }
        return low - 1
    }
}
