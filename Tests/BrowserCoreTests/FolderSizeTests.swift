import Testing
@testable import BrowserCore

@Suite struct FolderSizeTests {
    private func listing(_ items: [(name: String, isFolder: Bool, size: Int64, modified: UInt32)]) -> Listing {
        var new = Listing()
        for item in items {
            var entry = Entry()
            (entry.size, entry.modified, entry.flags) = (item.size, item.modified, item.isFolder ? .folder : [])
            new.append(entry, name: item.name)
        }
        return new
    }
    private let some = [("a", true, Int64(0), UInt32(1)), ("b", true, 0, 1), ("c", true, 0, 1), ("x.txt", false, 5, 1)]
    private func names(_ m: FolderModel) -> [String] { m.rows.indices.map(m.name) }

    @Test func measuredFoldersHaveASizeAndAreSortedByIt() {
        let m = FolderModel(sort: Sort(key: .size, reversed: true))
        m.replace(listing(some))
        #expect(m.size(0) == nil && m.size(3) == 5)
        m.setCursor(1)
        m.addSizes(["b": 10, "c": 30], sorts: false)
        #expect(names(m) == ["a", "b", "c", "x.txt"] && m.size(1) == 10, "nothing jumps while more come in")
        m.addSizes(["a": 20], sorts: true)
        #expect(names(m) == ["c", "a", "b", "x.txt"] && m.cursor == 2, "the cursor stays on its item")
        m.selectAll()
        #expect(m.selectedSize == 65)
        m.setSort(Sort(key: .size))
        #expect(names(m) == ["b", "a", "c", "x.txt"])
    }
    @Test func sizesStayWithTheirFoldersWhenTheListIsReadAgain() {
        let m = FolderModel(sort: Sort(key: .size))
        m.replace(listing(some))
        m.addSizes(["a": 20, "b": 10, "c": 5], sorts: true)
        // One was changed, and there is a new one in front.
        let new = listing([("a", true, 0, 1), ("aa", true, 0, 1), ("b", true, 0, 2), ("c", true, 0, 1)])
        m.replace(new, order: Sort(key: .size).order(new))
        #expect(m.rows.indices.map { "\(m.name($0)) \(m.size($0) ?? -1)" } == ["aa -1", "b -1", "c 5", "a 20"], "a folder that was changed is not known any more")
        #expect(m.copy().size(2) == 5)
        #expect(m.forgetSizes() && m.size(2) == nil && !m.forgetSizes())
    }
}
