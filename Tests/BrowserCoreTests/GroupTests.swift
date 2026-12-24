import Foundation
import Testing
@testable import BrowserCore

@Suite struct GroupTests {
    private var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }
    private func date(_ year: Int, _ month: Int, _ day: Int, hour: Int = 12) -> Date { calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))! }
    private func listing(_ items: [(String, Date, Int64, Entry.Flags)]) -> Listing {
        var l = Listing()
        for (name, changed, size, flags) in items { l.append(Entry(size: size, modified: UInt32(changed.timeIntervalSince1970), flags: flags), name: name) }
        return l
    }
    private func under(_ grouping: Grouping, _ l: Listing, now: Date) -> [String] {
        let groups = grouping.groups(l, now: now, calendar: calendar)
        return groups.of.map { groups.titles[Int($0)] }
    }

    @Test func datesGoFromTodayToYears() {
        let now = date(2026, 12, 24)
        let dates = [date(2026, 12, 24, hour: 0), date(2026, 12, 23), date(2026, 12, 18), date(2026, 12, 17), date(2026, 11, 25), date(2026, 11, 24), date(2026, 3, 1, hour: 0), date(2025, 12, 31), date(2019, 6, 1), date(2027, 1, 1)]
        let l = listing(dates.enumerated().map { ("\($0).txt", $1, 1, []) })
        #expect(under(.changed, l, now: now) == ["Today", "Yesterday", "Last 7 days", "Last 30 days", "Last 30 days", "November", "March", "2025", "2019", "Today"])
        #expect(Grouping.changed.groups(l, now: now, calendar: calendar).titles == ["Today", "Yesterday", "Last 7 days", "Last 30 days", "November", "March", "2025", "2019"])
    }
    @Test func inJanuaryWhatIsOlderThanThirtyDaysIsUnderLastYear() {
        let l = listing([("a", date(2026, 12, 1), 1, []), ("b", date(2026, 12, 20), 1, [])])
        #expect(under(.changed, l, now: date(2027, 1, 10)) == ["2026", "Last 30 days"])
    }
    @Test func sizes() {
        let l = listing([("big", Date(), 2_000_000_000, []), ("mid", Date(), 100_000_000, []), ("some", Date(), 1_000_000, []), ("small", Date(), 999_999, []), ("none", Date(), 0, []), ("dir", Date(), 0, .folder)])
        #expect(under(.size, l, now: Date()) == ["Over 1 GB", "100 MB to 1 GB", "1 MB to 100 MB", "Under 1 MB", "Empty", "Folders"])
        #expect(Grouping.size.groups(l).titles.first == "Folders")
    }
    @Test func kindsWithFoldersFirst() {
        let l = listing([("a.txt", Date(), 1, []), ("b.jpg", Date(), 1, []), ("z", Date(), 1, .folder), ("c.qq", Date(), 1, []), ("d", Date(), 1, [])])
        #expect(Grouping.kind.groups(l).titles == ["Folders", "Other files", "Pictures", "QQ files", "Texts"])
    }

    @Test func theModelShowsGroupAfterGroupAndKeepsTheOrderWithin() {
        let m = FolderModel()
        m.replace(listing([("a.txt", Date(), 1, []), ("b.jpg", Date(), 1, []), ("c.txt", Date(), 1, []), ("d.jpg", Date(), 1, []), ("e", Date(), 1, .folder)]))
        m.setCursor(m.row(named: "c.txt"))
        m.setGrouping(.kind)
        #expect((0..<m.count).map(m.name) == ["e", "b.jpg", "d.jpg", "a.txt", "c.txt"])
        #expect(m.headings.map(\.title) == ["Folders", "Pictures", "Texts"] && m.headings.map(\.row) == [0, 1, 3])
        #expect(m.cursor == 4, "the cursor stays on its item")
        m.setSort(Sort(key: .name, reversed: true))
        #expect((0..<m.count).map(m.name) == ["e", "d.jpg", "b.jpg", "c.txt", "a.txt"])
        m.setFilter("txt")
        #expect(m.headings.map(\.title) == ["Texts"] && m.headings.map(\.row) == [0])
        m.setFilter("")
        m.setGrouping(.none)
        #expect(m.headings.isEmpty && (0..<m.count).map(m.name) == ["e", "d.jpg", "c.txt", "b.jpg", "a.txt"])
    }
    @Test func aCopyForTheColumnsHasNoGroups() {
        let m = FolderModel()
        m.replace(listing([("b.txt", Date(), 1, []), ("a.zip", Date(), 1, [])]))
        m.setGrouping(.kind)
        #expect(m.copy().headings.isEmpty && m.copy().name(0) == "a.zip")
    }
    @Test func headingsStayQuickWithManyFiles() async {
        var listing = Listing()
        for i in 0..<100_000 { listing.append(Entry(size: Int64(i), modified: UInt32(1_700_000_000 + i * 600)), name: "file \(i).\(["txt", "jpg", "pdf", "zip"][i % 4])") }
        let model = FolderModel()
        model.replace(listing)
        for grouping in [Grouping.kind, .changed, .size] {
            let began = DispatchTime.now()
            model.setGrouping(grouping)
            let took = Double(DispatchTime.now().uptimeNanoseconds - began.uptimeNanoseconds) / 1e9
            print("grouping 100,000 by \(grouping): \(Int(took * 1000)) ms")
            // A debug build; the released one is several times quicker.
            #expect(took < 1.5 && !model.headings.isEmpty)
        }
    }
}
