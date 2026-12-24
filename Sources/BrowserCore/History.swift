/// The folders of a tab, back and forward, each with the item and the scroll position it was left with.
public struct History: Equatable, Sendable {
    public struct Visit: Equatable, Sendable, Codable {
        public var folder: String
        public var item: String?
        public var scroll: Double
        public init(_ folder: String, item: String? = nil, scroll: Double = 0) {
            self.folder = folder
            self.item = item
            self.scroll = scroll
        }
    }

    public private(set) var visits: [Visit]
    public private(set) var index = 0
    private static let limit = 200

    public init(_ folder: String) { visits = [Visit(folder)] }

    public var current: Visit { visits[index] }
    public var canGoBack: Bool { index > 0 }
    public var canGoForward: Bool { index < visits.count - 1 }

    /// Keeps where the view was, before it goes elsewhere.
    public mutating func leave(item: String?, scroll: Double) {
        visits[index].item = item
        visits[index].scroll = scroll
    }

    public mutating func go(to visit: Visit) {
        guard visit.folder != current.folder else { visits[index] = visit; return }
        visits.removeSubrange((index + 1)...)
        visits.append(visit)
        if visits.count > History.limit { visits.removeFirst(visits.count - History.limit) }
        index = visits.count - 1
    }

    public mutating func back() -> Visit? { move(-1) }
    public mutating func forward() -> Visit? { move(1) }

    /// Leaves out a folder that is no longer there. The current visit always stays.
    public mutating func forget(_ folder: String) {
        var kept: [Visit] = [], now = 0
        for (i, visit) in visits.enumerated() {
            if i == index {
                if kept.last?.folder == visit.folder { kept.removeLast() }
                now = kept.count
                kept.append(visit)
            } else if visit.folder != folder, visit.folder != kept.last?.folder { kept.append(visit) }
        }
        (visits, index) = (kept, now)
    }

    private mutating func move(_ step: Int) -> Visit? {
        guard visits.indices.contains(index + step) else { return nil }
        index += step
        return current
    }
}
