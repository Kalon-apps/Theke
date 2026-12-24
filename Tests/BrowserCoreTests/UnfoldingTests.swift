import Testing
@testable import BrowserCore

@Suite struct UnfoldingTests {
    private func listing(_ names: String...) -> Listing {
        var l = Listing()
        for name in names {
            let isFolder = name.hasSuffix("/"), name = isFolder ? String(name.dropLast()) : name
            var flags: Entry.Flags = isFolder ? .folder : []
            if name.hasPrefix(".") { flags.insert(.hidden) }
            l.append(Entry(id: 1, size: Int64(name.count), modified: 1, created: 1, flags: flags), name: name)
        }
        return l
    }
    /// b/ with "in/" (with "deep.txt") and "x1.txt"; a.txt, c/ and .h/ with "y.txt".
    private func model(_ sort: Sort = Sort()) -> FolderModel {
        var all = listing("b/", "a.txt", "c/", ".h/")
        all.open("b", listing("x1.txt", "in/", ".note"))
        all.open("b/in", listing("deep.txt"))
        all.open(".h", listing("y.txt"))
        let m = FolderModel(sort: sort)
        m.replace(all)
        return m
    }
    private func rows(_ m: FolderModel) -> [String] { (0..<m.count).map { String(repeating: "-", count: m.depth($0)) + m.name($0) } }

    @Test func whatIsInsideFollowsItsFolder() {
        let m = model()
        #expect(rows(m) == ["b", "-in", "--deep.txt", "-x1.txt", "c", "a.txt"])
        #expect((0..<m.count).map(m.relativePath) == ["b", "b/in", "b/in/deep.txt", "b/x1.txt", "c", "a.txt"])
        #expect(m.rowAbove(2) == 1 && m.rowAbove(3) == 0 && m.rowAbove(0) == nil && m.top(2) == "b" && m.top(5) == "a.txt")
        m.setSort(Sort(reversed: true))
        #expect(rows(m) == ["c", "b", "-in", "--deep.txt", "-x1.txt", "a.txt"])
        m.setSort(Sort(foldersFirst: false))
        #expect(rows(m) == ["a.txt", "b", "-in", "--deep.txt", "-x1.txt", "c"])
    }
    @Test func hiddenFoldersHideWhatIsInside() {
        let m = model()
        m.setShowHidden(true)
        #expect(rows(m) == [".h", "-y.txt", "b", "-in", "--deep.txt", "-.note", "-x1.txt", "c", "a.txt"])
        m.setShowHidden(false)
        #expect(m.count == 6)
    }
    @Test func aFindKeepsTheFoldersAboveIt() {
        let m = model()
        m.setFilter("deep")
        #expect(rows(m) == ["b", "-in", "--deep.txt"])
        m.setFilter("txt")
        #expect(rows(m) == ["b", "-in", "--deep.txt", "-x1.txt", "a.txt"])
        m.setFilter("")
        #expect(m.count == 6)
    }
    @Test func groupsKeepAFolderTogether() {
        let m = model()
        m.setGrouping(.kind)
        #expect(rows(m) == ["b", "-in", "--deep.txt", "-x1.txt", "c", "a.txt"] && m.headings.map(\.title) == ["Folders", "Texts"] && m.headings.map(\.row) == [0, 5], "\(m.headings)")
    }
    @Test func closingTakesOutAllBelow() {
        let m = model()
        var all = m.listing
        all.close("b")
        #expect(all.places == ["", ".h"] && all.count == 5 && all.isTree)
        all.close(".h")
        #expect(all == listing("b/", "a.txt", "c/", ".h/"))
        // "b" is not a beginning of "bb".
        var two = listing("b/", "bb/")
        two.open("b", listing("1")); two.open("bb", listing("2")); two.close("b")
        #expect(two.places == ["", "bb"] && two.relativePath(2) == "bb/2")
    }
    @Test func openingAgainReplaces() {
        var all = listing("b/")
        all.open("b", listing("old")); all.open("b", listing("new", "newer"))
        #expect((0..<all.count).map(all.relativePath) == ["b", "b/new", "b/newer"])
    }
    /// The folder went while it was read: nothing of it may stand among the others.
    @Test func whatHasNoFolderIsNotShown() {
        var all = listing("a.txt")
        all.open("gone", listing("x")); all.open("gone/deeper", listing("y"))
        let m = FolderModel()
        m.replace(all)
        #expect(rows(m) == ["a.txt"])
        m.selectAll()
        #expect(m.selectedCount == 1)
    }
    /// The finds of a search have places too, but are no tree.
    @Test func findsStayFlat() {
        var found = Listing()
        found.append(Entry(id: 1, size: 1, modified: 1, created: 1, flags: .folder), name: "b", in: "")
        found.append(Entry(id: 2, size: 1, modified: 1, created: 1, flags: []), name: "a", in: "b")
        let m = FolderModel()
        m.replace(found)
        #expect(m.depth(0) == 0 && m.depth(1) == 0 && m.rowAbove(1) == nil && m.top(1) == "a")
    }
}
