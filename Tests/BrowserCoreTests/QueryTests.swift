import Darwin
import Foundation
import TestFolders
import Testing
@testable import BrowserCore

@Suite struct QueryTests {
    private let calendar: Calendar = { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!; return c }()
    private func day(_ y: Int, _ m: Int, _ d: Int) -> Int64 { Int64(calendar.date(from: DateComponents(year: y, month: m, day: d))!.timeIntervalSince1970) }
    private func query(_ text: String) -> Query { Query(text, now: Date(timeIntervalSince1970: Double(day(2026, 12, 25)) + 40_000), calendar: calendar) }

    @Test func wordsAndConditions() {
        let q = query("Tax kind:pdf,picture size:>1.5mb 2025 in:\"two words\"")
        #expect(q.names.accepts("2025 tax.pdf") && !q.names.accepts("tax.pdf") && q.kinds == [.pdf, .picture] && q.size == 1_500_000...Int64.max && q.inside == "two words")
        #expect(query("").acceptsAll && query("kind: in:").acceptsAll && !query("kind:pdf").acceptsAll && !query("in:x").acceptsAll)
    }
    @Test(arguments: [("pictures", [Kind.Family.picture]), ("pic", [.picture]), ("document", [.pdf, .text, .table, .slides]), ("photo", [.picture]), ("movies", [.film]), ("folder", [.folder]), ("app", [.program])])
    func kinds(_ word: String, _ kinds: [Kind.Family]) { #expect(query("kind:" + word).kinds == Set(kinds)) }
    /// What isn't understood is looked for as it stands, so that nothing is quietly left out.
    @Test func whatIsNoCondition() {
        for text in ["kind:xyz", "size:big", "changed:never", "changed:2025-13", "changed:2025-1-1-1", "other:x", "size:1.2.3mb"] {
            let q = query(text)
            #expect(q.names.accepts(text) && !q.names.accepts("a") && !q.hasConditions, "\(text)")
        }
    }
    @Test func wordsInQuotesAreOneText() {
        let q = query("\"annual report\" kind:pdf")
        #expect(q.names.accepts("annual report 2025.pdf") && !q.names.accepts("report annual.pdf") && q.kinds == [.pdf])
        #expect(query("5\" kind:picture").kinds == [.picture] && query("5\" kind:picture").names.accepts("5\" lens.jpg"))
    }
    @Test func sizes() {
        #expect(query("size:10kb").size == 10_000...Int64.max && query("size:<1gb").size == 0...999_999_999 && query("size:>5").size == 5...Int64.max && query("size:<0").size == 0...0)
        #expect(query("size:99999999999999tb").size == nil)
    }
    @Test func dates() {
        #expect(query("changed:today").changed?.lowerBound == day(2026, 12, 25) && query("changed:yesterday").changed == day(2026, 12, 24)..<day(2026, 12, 25))
        #expect(query("changed:week").changed?.lowerBound == day(2026, 12, 19) && query("changed:2025").changed == day(2025, 1, 1)..<day(2026, 1, 1))
        #expect(query("changed:2024-02").changed == day(2024, 2, 1)..<day(2024, 3, 1) && query("changed:2024-02-29").changed == day(2024, 2, 29)..<day(2024, 3, 1))
        #expect(query("changed:<2024").changed == 1..<day(2024, 1, 1) && query("changed:>2024-06").changed?.lowerBound == day(2024, 6, 1))
        // A year mistyped, which no date reaches: nothing is found, and nothing breaks.
        #expect(query("changed:>6000").changed?.isEmpty == true && query("changed:>9999-12-31").changed?.isEmpty == true)
    }
    @Test func writing() {
        #expect(Query.with("tax", .kind, "pdf") == "tax kind:pdf" && Query.with("kind:pdf tax", .kind, "film") == "tax kind:film" && Query.with("kind:pdf tax", .kind, nil) == "tax")
        #expect(Query.with("", .inside, "two words") == "in:\"two words\"" && Query.value(.inside, in: "a in:\"two words\"") == "two words")
        #expect(Query.turned("two words kind:pdf", inside: true) == "kind:pdf in:\"two words\"")
        #expect(Query.turned("kind:pdf in:\"two words\"", inside: false) == "two words kind:pdf" && Query.turned("", inside: true) == "in:" && Query.isInside("in:"))
    }

    private func finds(_ t: TestFolder, _ text: String) -> [String] {
        let r = TreeSearch.run(t.path, Query(text))
        return (0..<r.found.count).map(r.found.relativePath).sorted()
    }
    @Test func searching() {
        let t = TestFolder()
        t.file("a/report.txt", "The Quick brown fox"); t.file("a/b/notes.md", "nothing quick here"); t.file("a/b/photo.jpg", "quick\0 brown")
        t.file("quick.txt", "slow"); t.file("old.txt", "QUICK", changed: 100); t.folder("quick folder")
        try? FileManager.default.createSymbolicLink(atPath: t.path + "/link.txt", withDestinationPath: t.path + "/a/report.txt")
        #expect(finds(t, "in:quick") == ["a/b/notes.md", "a/report.txt", "old.txt"])
        #expect(finds(t, "in:\"quick brown\"") == ["a/report.txt"] && finds(t, "report in:quick") == ["a/report.txt"] && finds(t, "in:quick changed:<1980") == ["old.txt"])
        #expect(finds(t, "kind:folder quick") == ["quick folder"] && finds(t, "quick") == ["quick folder", "quick.txt"])
        #expect(finds(t, "in:absent") == [])
    }
    @Test func tags() {
        let t = TestFolder()
        for (name, tags) in [("a/red.txt", ["Red\n6"]), ("work.txt", ["Work\n0", "Blue\n4"]), ("none.txt", [])] {
            let path = t.file(name, "x"), data = try! PropertyListSerialization.data(fromPropertyList: tags, format: .binary, options: 0)
            _ = data.withUnsafeBytes { setxattr(path, "com.apple.metadata:_kMDItemUserTags", $0.baseAddress, data.count, 0, XATTR_NOFOLLOW) }
        }
        #expect(finds(t, "tag:red") == ["a/red.txt"] && finds(t, "tag:WOR") == ["work.txt"] && finds(t, "tag:blue none").isEmpty && finds(t, "tag:blue in:x") == ["work.txt"])
        #expect(Query("tag:red").needsFiles && !Query("tag:red").acceptsAll && Query("tag:").acceptsAll)
    }
    @Test func capitalsOfAllAlphabets() {
        let t = TestFolder(), piece = 256 << 10
        t.file("a.txt", "GRÖSSE ÜBERBLICK"); t.file("b.txt", "москва"); t.file("c.txt", "ΑΘΗΝΑ")
        #expect(finds(t, "in:überblick") == ["a.txt"] && finds(t, "in:grösse") == ["a.txt"] && finds(t, "in:МОСКВА") == ["b.txt"] && finds(t, "in:αθηνα") == ["c.txt"] && finds(t, "in:u\u{308}berblick") == ["a.txt"])
        // The two bytes of one letter in two pieces.
        t.data("d.txt", Data(repeating: 120, count: piece - 1) + Data("ÜX9".utf8)); t.data("e.txt", Data(repeating: 120, count: piece - 1) + Data("É".utf8))
        #expect(finds(t, "in:üx9") == ["d.txt"] && finds(t, "in:é") == ["e.txt"])
    }
    /// Texts from some programs keep "ä" as an a and its two dots.
    @Test func lettersOfTwoParts() {
        let t = TestFolder()
        t.file("one.txt", "die \u{C4}pfel"); t.file("two.txt", "die A\u{308}pfel"); t.file("other.txt", "die Apfel")
        for typed in ["in:äpfel", "in:a\u{308}pfel", "in:ÄPFEL"] { #expect(finds(t, typed) == ["one.txt", "two.txt"], "\(typed)") }
        t.file("long.txt", String(repeating: "x", count: (256 << 10) - 4) + "a\u{308}pfel")
        #expect(finds(t, "in:äpfel") == ["long.txt", "one.txt", "two.txt"], "also across two pieces")
    }
    /// What a file holds says whether it is a text, not how its name ends.
    @Test func textsOfAnyName() {
        let t = TestFolder(), names = ["Makefile", "README", "nginx.conf", "server.log", "strange.q7", "tool"]
        for name in names { t.file(name, "a needle in it\n") }
        t.data("picture.txt", Data([0x89, 0x50, 0, 0]) + Data("needle".utf8))
        #expect(finds(t, "in:needle") == names)
    }
    /// A word that lies across two pieces of a large file, and one at its very end.
    @Test func largeFiles() {
        let t = TestFolder(), piece = 256 << 10
        for at in [piece - 3, piece, 2 * piece - 5, 3 * piece - 6] {
            var text = [UInt8](repeating: 120, count: 3 * piece)
            text.replaceSubrange(at..<at + 6, with: Array("NeedLe".utf8))
            t.data("big-\(at).txt", Data(text))
        }
        #expect(finds(t, "in:needle").count == 4 && finds(t, "in:needles").isEmpty)
    }
    @Test func itStopsAndKeepsItsLimit() {
        let t = TestFolder()
        for i in 0..<60 { t.file("\(i % 6)/\(i).txt", "word") }
        #expect(TreeSearch.run(t.path, Query("in:word"), .init(limit: 20)).reachedLimit)
        #expect(TreeSearch.run(t.path, Query("in:word"), goOn: { false }).found.count == 0)
    }
    @Test func filteringAFolder() {
        var l = Listing()
        for (name, size) in [("a.pdf", 10), ("b.pdf", 2_000_000), ("c.jpg", 3_000_000)] { l.append(Entry(id: 1, size: Int64(size), modified: 1, created: 1, flags: []), name: name) }
        let m = FolderModel()
        m.replace(l)
        m.setFilter("kind:pdf size:>1mb")
        #expect((0..<m.count).map(m.name) == ["b.pdf"])
        m.setFilter("size:>1mb")
        #expect(m.count == 2)
    }
}
