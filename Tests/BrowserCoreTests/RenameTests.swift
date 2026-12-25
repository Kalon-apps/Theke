import Testing
@testable import BrowserCore

@Suite struct RenameRuleTests {
    private func item(_ name: String, changed: UInt32 = 0) -> RenameRule.Item {
        let dot = name.lastIndex(of: ".").flatMap { $0 == name.startIndex ? nil : $0 } ?? name.endIndex
        return .init(name: name, ending: String(name[dot...]), changed: changed)
    }
    private func names(_ rule: RenameRule, _ names: [String], others: [String] = [], ignoresCase: Bool = true) -> [String] {
        preview(rule, names, others: others, ignoresCase: ignoresCase).rows.map(\.new)
    }
    private func preview(_ rule: RenameRule, _ names: [String], others: [String] = [], ignoresCase: Bool = true) -> RenameRule.Preview {
        rule.preview(names.map { item($0) }, others: others, ignoresCase: ignoresCase) { new, _ in new.isEmpty ? "it needs a name" : new.contains("/") ? "this name is not allowed" : nil }
    }
    private func rule(_ change: (inout RenameRule) -> Void) -> RenameRule { var r = RenameRule(); change(&r); return r }

    @Test func replacingLeavesTheEndingUnlessAsked() {
        var r = rule { $0.find = "a"; $0.with = "o" }
        #expect(names(r, ["data.tar", "map.map"]) == ["doto.tar", "mop.map"])
        r.changesEnding = true
        #expect(names(r, ["data.tar", "map.map"]) == ["doto.tor", "mop.mop"])
        #expect(names(rule { $0.find = ""; $0.with = "x" }, ["a.txt"]) == ["a.txt"])
    }
    @Test func patternsKeepWhatIsInBrackets() {
        let r = rule { $0.isPattern = true; $0.find = "IMG_(\\d+)"; $0.with = "photo $1" }
        #expect(names(r, ["IMG_001.jpg", "other.jpg"]) == ["photo 001.jpg", "other.jpg"])
        let broken = preview(rule { $0.isPattern = true; $0.find = "(" }, ["a"])
        #expect(broken.mistake == "The regular expression is incomplete" && !broken.isReady && broken.rows.map(\.new) == ["a"])
        #expect(names(rule { $0.find = "("; $0.with = "" }, ["a(.txt"]) == ["a.txt"], "without the switch a bracket is a bracket")
    }
    @Test func addingBeforeAndAfter() {
        #expect(names(rule { $0.way = .add; $0.added = " old" }, ["a.txt", ".profile"]) == ["a old.txt", ".profile old"])
        #expect(names(rule { $0.way = .add; $0.added = "old "; $0.isBefore = true }, ["a.txt"]) == ["old a.txt"])
    }
    @Test func numbers() {
        #expect(names(rule { $0.way = .number; $0.start = 9; $0.width = 3 }, ["a.jpg", "b.png"]) == ["a 009.jpg", "b 010.png"])
        #expect(names(rule { $0.way = .number; $0.base = "Trip"; $0.isBefore = true; $0.start = 0 }, ["a.jpg", "b.jpg"]) == ["0 Trip.jpg", "1 Trip.jpg"])
    }
    @Test func upperAndLower() {
        #expect(names(rule { $0.way = .letters; $0.letters = .upper }, ["ab cd.Txt"]) == ["AB CD.Txt"])
        #expect(names(rule { $0.way = .letters; $0.letters = .lower; $0.changesEnding = true }, ["AB.Txt"]) == ["ab.txt"])
        #expect(names(rule { $0.way = .letters; $0.letters = .words }, ["my big TRIP.txt"]) == ["My Big Trip.txt"])
    }
    @Test func theDateOfTheFile() {
        var r = rule { $0.way = .date; $0.isBefore = true }
        // Noon, so that every time zone gives the same day.
        let p = r.preview([item("a.txt", changed: 1_700_049_600), item("b")], others: [], ignoresCase: true) { _, _ in nil }
        #expect(p.rows.map(\.new) == ["2023-11-15 a.txt", "b"] && p.rows[1].problem == "its date is unknown" && !p.isReady)
        r.isBefore = false
        #expect(r.preview([item("a.txt", changed: 1_700_049_600)], others: [], ignoresCase: true) { _, _ in nil }.rows[0].new == "a 2023-11-15.txt")
    }
    @Test func clashesAreSeenBefore() {
        let r = rule { $0.find = "a"; $0.with = "b" }
        #expect(preview(r, ["a.txt", "b.txt"]).rows.map(\.problem) == ["another item would get the same name", nil])
        #expect(preview(r, ["a1", "c"], others: ["B1"]).rows.map(\.problem) == ["the name is taken", nil])
        #expect(preview(r, ["a1"], others: ["B1"], ignoresCase: false).problems == 0)
        #expect(preview(rule { $0.find = "a"; $0.with = "" }, ["a"]).rows[0].problem == "it needs a name")
    }
    @Test func namesMayChangePlacesAndCase() {
        let swap = rule { $0.isPattern = true; $0.find = "^(.) (.)$"; $0.with = "$2 $1" }
        #expect(preview(swap, ["a b", "b a"]).problems == 0 && preview(swap, ["a b", "b a"]).changes == 2)
        let upper = preview(rule { $0.way = .letters; $0.letters = .upper }, ["a", "b"], others: ["c"])
        #expect(upper.problems == 0 && upper.changes == 2 && upper.isReady)
        #expect(!preview(RenameRule(), ["a"]).isReady, "nothing to do is not ready")
    }
    @Test func tenThousandAreSoonDone() {
        let all = (0..<10_000).map { item("photo \($0).jpg") }, others = (0..<10_000).map { "other \($0)" }
        let began = ContinuousClock.now
        let p = rule { $0.find = "photo"; $0.with = "trip" }.preview(all, others: others, ignoresCase: true) { _, _ in nil }
        #expect(p.changes == 10_000 && p.problems == 0 && ContinuousClock.now - began < .seconds(1))
    }
}
