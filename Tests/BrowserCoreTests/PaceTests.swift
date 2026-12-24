import Testing
@testable import BrowserCore

/// Speed and time left of a long copy.
@Suite struct PaceTests {
    @Test func nothingIsSaidInTheFirstSeconds() {
        var pace = Pace()
        #expect(pace.estimate(total: 100, after: 3) == nil)
        for second in 0...2 { pace.add(Int64(second) * 10, at: Double(second)) }
        #expect(pace.estimate(total: 1000, after: 3) == nil)
        pace.add(30, at: 3)
        let now = pace.estimate(total: 1000, after: 3)
        #expect(now?.speed == 10 && now?.left == 97)
        pace.reset()
        pace.add(40, at: 100)
        #expect(pace.estimate(total: 1000, after: 3) == nil, "measured anew after a pause")
    }
    @Test func onlyTheLastSecondsCountForTheSpeed() {
        var pace = Pace()
        for second in 0...20 { pace.add(second <= 10 ? Int64(second) * 1000 : 10_000 + Int64(second - 10) * 10, at: Double(second)) }
        #expect(pace.estimate(total: 20_000, after: 3)?.speed == 10)
    }
    @Test(arguments: [(2.0, "about 5 s left"), (41, "about 45 s left"), (59, "about 1 min left"), (200, "about 3 min left"), (3600, "about 1 h left"), (5400, "about 1 h 30 min left")])
    func theTimeIsRounded(seconds: Double, text: String) {
        #expect(Pace.left(seconds) == text)
    }
}
