/// How fast a long copy goes and how long it will still take, from what was done in the last few seconds.
public struct Pace: Sendable {
    private var began: Double?
    private var seen: [(time: Double, done: Int64)] = []
    public init() {}

    public mutating func add(_ done: Int64, at time: Double) {
        began = began ?? time
        seen.append((time, done))
        // One that is older than the span stays, to measure from.
        while seen.count > 2, seen[1].time <= time - 5 { seen.removeFirst() }
    }
    /// After a pause it is measured anew.
    public mutating func reset() { (began, seen) = (nil, []) }

    /// Bytes a second, and seconds left; nil in the first `after` seconds, or while nothing moves.
    public func estimate(total: Int64, after: Double) -> (speed: Int64, left: Double)? {
        guard let began, let first = seen.first, let last = seen.last, last.time - began >= after, last.time > first.time else { return nil }
        let speed = Double(last.done - first.done) / (last.time - first.time)
        guard speed >= 1, total > last.done else { return nil }
        return (Int64(speed), Double(total - last.done) / speed)
    }

    /// "about 3 min left". Rounded, so that it doesn't change with every look.
    public static func left(_ seconds: Double) -> String {
        switch seconds {
        case ..<50: return "about \(max(1, Int((seconds / 5).rounded(.up))) * 5) s left"
        case ..<3570: return "about \(max(1, Int((seconds / 60).rounded()))) min left"
        default:
            let minutes = Int((seconds / 600).rounded()) * 10
            return "about \(minutes / 60) h" + (minutes % 60 == 0 ? "" : " \(minutes % 60) min") + " left"
        }
    }
}
