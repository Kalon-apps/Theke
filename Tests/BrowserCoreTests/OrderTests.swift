import Testing
@testable import BrowserCore

func listing(_ names: [String], _ change: (Int, inout Entry) -> Void = { _, _ in }) -> Listing {
    var l = Listing()
    for (i, name) in names.enumerated() {
        var e = Entry()
        if name.hasSuffix("/") { e.flags = .folder }
        if name.hasPrefix(".") { e.flags.insert(.hidden) }
        change(i, &e)
        l.append(e, name: name.hasSuffix("/") ? String(name.dropLast()) : name)
    }
    return l
}

@Suite struct OrderTests {
    private func ordered(_ names: [String], _ sort: Sort = Sort(), _ change: (Int, inout Entry) -> Void = { _, _ in }) -> [String] {
        let l = listing(names, change)
        return sort.order(l).map { l.name(Int($0)) }
    }

    @Test func numbersByValue() {
        #expect(ordered(["file 10", "file 9", "file 100", "file 1"]) == ["file 1", "file 9", "file 10", "file 100"])
        #expect(ordered(["v1.10", "v1.9", "v1.9.1"]) == ["v1.9", "v1.9.1", "v1.10"])
        #expect(ordered(["a007", "a6", "a08"]) == ["a6", "a007", "a08"])
    }
    @Test func capitalsAndAccentsDoNotCount() {
        #expect(ordered(["b", "A", "ä", "C", "a"]) == ["A", "a", "ä", "b", "C"])
        #expect(ordered(["Zebra", "überall", "Ulm"]) == ["überall", "Ulm", "Zebra"])
    }
    @Test func foldersComeFirstUnlessToldOtherwise() {
        #expect(ordered(["a", "z/", "b/"]) == ["b", "z", "a"])
        #expect(ordered(["a", "z/", "b/"], Sort(foldersFirst: false)) == ["a", "b", "z"])
    }
    @Test func turningAroundKeepsFoldersFirst() {
        #expect(ordered(["a", "c", "z/", "b/"], Sort(reversed: true)) == ["z", "b", "c", "a"])
    }
    @Test func hiddenLast() {
        #expect(ordered(["b", ".a", ".z/", "c/"], Sort(hiddenLast: true)) == ["c", "b", ".z", ".a"])
    }
    @Test func otherOrdersFallBackToTheName() {
        let sizes: (Int, inout Entry) -> Void = { i, e in e.size = [5, 9, 5, 1][i] }
        #expect(ordered(["c", "b", "a", "d"], Sort(key: .size), sizes) == ["d", "a", "c", "b"])
        #expect(ordered(["c", "b", "a", "d"], Sort(key: .size, reversed: true), sizes) == ["b", "a", "c", "d"])
        #expect(ordered(["x", "y"], Sort(key: .changed)) { i, e in e.modified = [9, 3][i] } == ["y", "x"])
        #expect(ordered(["x", "y"], Sort(key: .created)) { i, e in e.created = [9, 3][i] } == ["y", "x"])
        #expect(ordered(["x", "y"], Sort(key: .added)) { i, e in e.added = [9, 3][i] } == ["y", "x"])
    }
    @Test func kindsByTheirName() {
        #expect(ordered(["b.zip", "a.txt", "c.jpg", "a.zip"], Sort(key: .kind)) == ["a.zip", "b.zip", "c.jpg", "a.txt"])
    }
    @Test func sameItemsAlwaysGiveTheSameOrder() {
        let names = ["readme", "README", "Readme", "rEADME"]
        #expect(ordered(names) == ordered(names.reversed()))
    }
    @Test func nothingToOrder() { #expect(ordered([]) == []) }
}

@Suite struct ModelTests {
    private func model(_ names: [String], hidden: Bool = false) -> FolderModel {
        let m = FolderModel(showHidden: hidden)
        m.replace(listing(names))
        return m
    }
    private func shown(_ m: FolderModel) -> [String] { (0..<m.count).map(m.name) }
    private func selected(_ m: FolderModel) -> [String] { m.selectedRows.map(m.name) }

    @Test func hiddenItemsAreLeftOutUntilAskedFor() {
        let m = model(["a", ".b"])
        #expect(shown(m) == ["a"] && m.hiddenCount == 1)
        m.setShowHidden(true)
        #expect(shown(m) == [".b", "a"] && m.hiddenCount == 0)
    }
    @Test func movingSelectsOneAndStopsAtTheEnds() {
        let m = model(["a", "b", "c"])
        #expect(m.cursor == nil && m.selectedCount == 0)
        m.move(1)
        #expect(selected(m) == ["a"])
        m.move(1)
        #expect(selected(m) == ["b"])
        m.move(50)
        #expect(selected(m) == ["c"])
        m.move(-50)
        #expect(selected(m) == ["a"])
    }
    @Test func upWithoutACursorBeginsAtTheEnd() {
        let m = model(["a", "b"])
        m.move(-1)
        #expect(selected(m) == ["b"])
    }
    @Test func shiftExtendsFromWhereItBegan() {
        let m = model(["a", "b", "c", "d"])
        m.setCursor(1)
        m.move(2, extending: true)
        #expect(selected(m) == ["b", "c", "d"])
        m.move(-3, extending: true)
        #expect(selected(m) == ["a", "b"] && m.cursor == 0)
    }
    @Test func toggleLeavesTheOthers() {
        let m = model(["a", "b", "c"])
        m.setCursor(0)
        m.toggle(2)
        #expect(selected(m) == ["a", "c"])
        m.toggle(0)
        #expect(selected(m) == ["c"] && m.selectedCount == 1)
    }
    @Test func allNoneInvertAndPatternActOnWhatIsOnShow() {
        let m = model(["a.jpg", "b.txt", "c.JPG", ".d.jpg"])
        m.selectAll()
        #expect(m.selectedCount == 3)
        m.invert()
        #expect(m.selectedCount == 0)
        m.select(NameTest(pattern: "*.jpg"))
        #expect(selected(m) == ["a.jpg", "c.JPG"])
        m.invert()
        #expect(selected(m) == ["b.txt"])
        m.deselect()
        #expect(m.selectedCount == 0)
    }
    @Test func aChangedFolderKeepsCursorAndSelection() {
        let m = model(["a", "b", "c"])
        m.setCursor(1)
        m.toggle(2)
        m.replace(listing(["0", "a", "b", "c", "d"]))
        #expect(selected(m) == ["b", "c"] && m.name(m.cursor!) == "c")
        m.move(-1, extending: true)
        #expect(selected(m) == ["b", "c"])
    }
    @Test func theCursorKeepsThePlaceOfAnItemThatIsGone() {
        let m = model(["a", "b", "c", "d", "e"])
        m.setCursor(1)
        m.move(2, extending: true)
        // It went by itself: nobody has chosen the next one.
        m.replace(listing(["a", "e"]))
        #expect(selected(m) == [] && m.cursor == 1 && m.isAdrift && m.chosenRows.isEmpty)
        m.setCursor(1)
        #expect(!m.isAdrift && m.chosenRows == [1])
        // A change of our own took it away.
        m.leaving = ["e"]
        m.replace(listing(["a"]))
        #expect(selected(m) == ["a"] && !m.isAdrift)
        m.replace(listing([]))
        #expect(m.cursor == nil && m.selectedCount == 0)
    }
    @Test func aNewFolderHasNoCursorByItself() {
        let m = model([])
        m.replace(listing(["a"]))
        #expect(m.cursor == nil && m.selectedCount == 0)
    }
    @Test func theFilterHidesAndUnselects() {
        let m = model(["apple", "banana", "Árbol", "cherry"])
        m.selectAll()
        m.setFilter("A R")
        #expect(shown(m) == ["Árbol"] && selected(m) == ["Árbol"])
        m.setFilter("")
        #expect(m.count == 4 && m.selectedCount == 1)
        m.setFilter("zzz")
        #expect(m.count == 0 && m.cursor == nil && m.selectedCount == 0)
        m.setFilter("ch")
        #expect(selected(m) == ["cherry"])
    }
    @Test func anotherOrderKeepsTheItems() {
        let m = model(["a", "b", "c"])
        m.setCursor(0)
        m.setSort(Sort(reversed: true))
        #expect(shown(m) == ["c", "b", "a"] && selected(m) == ["a"] && m.cursor == 2)
    }
    @Test func hidingTheItemUnderTheCursorKeepsTheOthersSelected() {
        let m = model(["a.jpg", "b.txt", "c.jpg"])
        m.selectAll()
        m.setCursorAlone(1)
        m.setFilter("jpg")
        #expect(selected(m) == ["a.jpg", "c.jpg"] && m.cursor != nil)
    }
    @Test func aDraggedAreaSelectsItsRows() {
        let m = model(["a", "b", "c", "d"])
        m.select(rows: 1...9)
        #expect(selected(m) == ["b", "c", "d"] && m.cursor == 3)
    }
    @Test func sizesOfFilesAreAdded() {
        let m = FolderModel()
        m.replace(listing(["a", "b/", "c"]) { i, e in e.size = Int64(i + 1) * 100 })
        m.selectAll()
        #expect(m.selectedSize == 400)
    }
}

@Suite struct NameTestTests {
    @Test func everyWordInAnyOrder() {
        #expect(NameTest(words: "copy FINAL").accepts("Final copy 2.txt"))
        #expect(!NameTest(words: "final x").accepts("Final copy"))
        #expect(NameTest(words: "uber").accepts("Überblick"))
        #expect(NameTest(words: "über").accepts("ueber und uberall"))
        #expect(NameTest(words: "  ").acceptsAll)
    }
    @Test func patterns() {
        #expect(NameTest(pattern: "*.jpg").accepts("a.JPG"))
        #expect(!NameTest(pattern: "*.jpg").accepts("a.jpg.txt"))
        #expect(NameTest(pattern: "a?c*").accepts("aöc"))
        #expect(NameTest(pattern: "?").accepts("漢"))
        #expect(!NameTest(pattern: "?").accepts("漢字"))
        #expect(NameTest(pattern: "*a*b*").accepts("xxaxxbxx"))
        #expect(NameTest(pattern: "").accepts("") && !NameTest(pattern: "").accepts("a"))
    }
    /// This pattern takes forever with a simple matcher.
    @Test(.timeLimit(.minutes(1))) func aHardPatternIsStillQuick() {
        #expect(!NameTest(pattern: "*a*a*a*a*a*a*a*a*a*a*b").accepts(String(repeating: "a", count: 250)))
    }
}
