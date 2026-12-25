import AppKit
import BrowserCore
import TestFolders
import Testing
@testable import Browser

/// What the fourteenth review found: what the window hands to the part that changes files.
@MainActor @Suite(.serialized) struct FourteenthReviewTests {
    /// Work: Old (contract.pdf, draft 1.txt, draft 2.txt; open), draft 3.txt.
    private func work(_ size: NSSize = NSSize(width: 1000, height: 640)) async -> Stage {
        let t = TestFolder()
        for n in ["Old/draft 1.txt", "Old/draft 2.txt", "Old/contract.pdf", "draft 3.txt"] { t.file("Work/" + n, n) }
        t.folder("Else")
        let s = await Stage.changing(t, at: "Work", size: size, vim: false)
        await s.press("cmd+right")
        return s
    }
    private func chosen(_ s: Stage) -> [String] { s.pane.chosenPaths.map { String($0.dropFirst(s.home.path.count + 6)) }.sorted() }

    /// The folder stands there only as the way to what was found.
    @Test func whatTheFilterHidesStays() async {
        let s = await work()
        s.pane.find(.filter, "draft"); await s.settle()
        for sweep in ["cmd+a", "cmd+shift+i", "range", "area"] {
            s.pane.shown.deselect()
            switch sweep {
            case "range": s.pane.shown.setCursor(0); s.pane.shown.setCursor(3, extending: true)
            case "area": s.window.rows(s.window.list, dragged: IndexSet(0...3))
            default: await s.press(sweep)
            }
            #expect(!s.selected.contains("Old") && chosen(s) == ["Old/draft 1.txt", "Old/draft 2.txt", "draft 3.txt"], "\(sweep): \(s.selected) \(chosen(s))")
        }
        await s.press("cmd+a alt+cmd+backspace")
        #expect(s.question?.first == "Delete 3 items permanently?")
        await s.press("y"); _ = await s.until { !s.has("Work/Old/draft 1.txt") }
        #expect(s.has("Work/Old/contract.pdf") && !s.has("Work/draft 3.txt"))
    }
    @Test func movingTakesOnlyWhatIsSeen() async {
        let s = await work()
        s.pane.find(.filter, "draft"); await s.settle()
        await s.press("cmd+a cmd+x")
        s.window.go(s.home.path + "/Else"); await s.settle()
        await s.press("cmd+v"); _ = await s.until { s.has("Else/draft 3.txt") }
        #expect(s.has("Else/draft 1.txt") && s.has("Work/Old/contract.pdf") && !s.has("Else/Old"), "\(s.status)")
    }
    @Test func oneTakenOffTheSelectionStays() async {
        for row in 1...3 {
            let s = await work()
            await s.press("cmd+a")
            #expect(chosen(s) == ["Old", "draft 3.txt"])
            let name = s.pane.shown.relativePath(row)
            s.window.rows(s.window.list, pressed: row, .command); s.window.rows(s.window.list, released: row, .command); await s.settle()
            #expect(!s.selected.contains("Old") && s.pane.shown.selectedCount == 3)
            await s.press("cmd+backspace"); _ = await s.until { !s.has("Work/draft 3.txt") }
            #expect(s.has("Work/" + name) && ((try? FileManager.default.contentsOfDirectory(atPath: s.home.path + "/Work/Old")) ?? []).count == 1, "\(name)")
        }
    }
    /// The only one in its folder: nothing else would tell that the folder is not meant as a whole.
    @Test func theOnlyOneTakenOffStays() async {
        let t = TestFolder(); t.file("Work/Old/one", "1"); t.file("Work/two", "2")
        let s = await Stage.changing(t, at: "Work", vim: false)
        await s.press("cmd+right cmd+a")
        s.pane.shown.toggle(1)
        #expect(chosen(s) == ["two"])
        s.pane.shown.setCursor(1); s.pane.shown.invert()
        #expect(chosen(s) == ["two"], "\(chosen(s))")
        s.pane.shown.setCursor(0); s.pane.shown.setCursor(1, extending: true)
        #expect(chosen(s) == ["Old"], "all of it")
    }
    /// A folder that is chosen by itself goes as a whole, as one that is closed does.
    @Test func anOpenFolderByItself() async {
        let s = await work()
        await s.press("home")
        #expect(s.selected == ["Old"] && chosen(s) == ["Old"])
        await s.press("alt+cmd+backspace")
        #expect(s.question == ["Delete “Old” permanently?", "Including the contents, 4 items will be deleted.", "This can't be undone."], "\(s.question ?? [])")
        s.picture("good-folder-dark")
        await s.press("escape")
        #expect(s.has("Work/Old/contract.pdf"))
    }
    /// With something in it that the filter hides, nothing is done to it unseen.
    @Test(arguments: ["cmd+backspace", "alt+cmd+backspace", "cmd+x", "cmd+c", "cmd+d"]) func aFolderThatHoldsHiddenOnes(key: String) async {
        let s = await work()
        s.pane.find(.filter, "draft"); await s.settle()
        s.pane.shown.setCursor(0)
        await s.press(key)
        #expect(s.status == "“Old” also contains items hidden by the filter. Press Esc to show them" && s.question == nil && s.has("Work/Old/contract.pdf"), "\(s.status)")
        let list = s.window.list, event = NSEvent.mouseEvent(with: .leftMouseDragged, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
        s.window.rows(list, drag: 0, event)
        #expect(!s.outside.notes.contains { $0.hasPrefix("drag") }, "\(s.outside.notes)")
        await s.press("escape")
        #expect(s.pane.finding == nil)
    }
    /// A closed folder that is found by its name is a find like any other: it goes as a whole, also in the grid.
    @Test(arguments: [Command.view_list, .view_grid, .view_columns]) func aClosedFolderThatIsFound(view: Command) async {
        let t = TestFolder(); t.file("Work/draft old/contract.pdf", "c"); t.file("Work/draft.txt", "d"); t.file("Work/other/x", "x")
        let s = await Stage.changing(t, at: "Work", vim: false)
        s.window.run(view); await s.settle()
        s.pane.find(.filter, "draft"); await s.settle()
        await s.press("cmd+a")
        #expect(chosen(s) == ["draft old", "draft.txt"] && s.selected.contains("draft old"))
        s.pane.shown.setCursor(s.rows.firstIndex(of: "draft old")!)
        #expect(chosen(s) == ["draft old"])
        await s.press("cmd+backspace"); _ = await s.until { !s.has("Work/draft old") }
        #expect(!s.has("Work/draft old") && s.has(".Trash/draft old/contract.pdf") && s.has("Work/other/x"), "\(s.status)")
    }
    /// In the finds of a search a folder and what is in it stand side by side.
    @Test func finds() async {
        let t = TestFolder()
        for n in ["draft/draft a.txt", "draft/draft b.txt", "draft/other", "draft c.txt"] { t.file("Work/" + n, n) }
        let s = await Stage.changing(t, at: "Work", vim: false)
        s.pane.find(.search, "draft"); await s.settle()
        await s.press("cmd+a")
        #expect(chosen(s) == ["draft", "draft c.txt"] && s.rows.count == 4)
        s.pane.shown.toggle(s.rows.firstIndex(of: "draft a.txt")!)
        #expect(chosen(s) == ["draft c.txt", "draft/draft b.txt"], "\(chosen(s))")
        await s.press("cmd+a alt+cmd+backspace")
        #expect(s.question?.dropFirst().first == "Including the contents, 5 items will be deleted.", "\(s.question ?? [])")
    }
    @Test func theFirstFindGetsTheCursor() async {
        let s = await work()
        await s.press("end cmd+f d r a f t space 1")
        #expect(s.cursor == "draft 1.txt" || s.cursor == "draft 3.txt" && s.rows.count > 2, "\(s.cursor ?? "") \(s.rows)")
    }
    /// A new file comes into a folder that was chosen with all that is in it.
    @Test func whatComesLaterIsNotChosen() async {
        let s = await work()
        await s.press("cmd+a")
        s.home.file("Work/Old/late.txt", "late"); s.window.run(.refresh)
        #expect(await s.until { s.rows.contains("late.txt") })
        #expect(!chosen(s).contains("Old") && !chosen(s).contains("Old/late.txt") && chosen(s).count == 4, "\(chosen(s))")
    }
    @Test func infoCountsWhatIsChosen() async {
        let t = TestFolder(); t.file("W/A/a1", "1"); t.file("W/A/a2", "1"); t.file("W/B/b1", String(repeating: "b", count: 5000)); t.folder("W/C")
        let s = await Stage.changing(t, at: "W", vim: false)
        await s.press("cmd+right cmd+a cmd+i")
        #expect(s.window.info?.subject.title == "3 items" && s.window.info?.subject.folders.map(Paths.name) == ["A", "B", "C"], "\(String(describing: s.window.info?.subject))")
    }
    @Test func twoLockedArchivesOfTheSameName() async {
        let t = TestFolder(); t.file("W/A/one.txt", "one"); t.file("W/B/two.txt", "two")
        let s = await Stage.changing(t, at: "W", vim: false), w = s.home.path + "/W"
        for (folder, file) in [("A", "one.txt"), ("B", "two.txt")] { runTool("/usr/bin/zip", ["-q", "-P", "x", "x.zip", file], in: w + "/" + folder); s.home.remove("W/\(folder)/\(file)") }
        s.window.extract([w + "/A/x.zip", w + "/B/x.zip"], to: w); await s.settle()
        await s.press("x return"); _ = await s.until { s.has("W/one.txt") && s.question != nil }
        await s.press("x return"); _ = await s.until { s.has("W/two.txt") }
        #expect(s.has("W/one.txt") && s.has("W/two.txt") && !s.has("W/one 2.txt"))
    }
    /// A column that left the screen while its folder was read again.
    @Test func aColumnThatIsGone() async {
        let t = TestFolder.ordinary()
        for i in 0..<300 { t.file("Documents/n\(i).txt", "") }
        let s = await Stage.changing(t, at: "Documents/Notes", vim: false)
        s.haveBeen(in: "Documents", "Downloads")
        s.window.run(.view_columns); await s.settle()
        for round in 1...12 {
            s.window.go(s.home.path + "/Documents/Notes"); await s.settle(); s.draw(); await s.settle()
            t.file("Documents/arrived \(round).txt", "x")
            try? await Task.sleep(for: .milliseconds(round * 29 % 330))
            s.window.run(.go_downloads)
            try? await Task.sleep(for: .milliseconds(60)); await s.settle()
        }
        #expect(s.folder == "/Downloads")
    }
}
