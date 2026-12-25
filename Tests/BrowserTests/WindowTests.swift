import AppKit
import BrowserCore
import TestFolders
import Testing
@testable import Browser

@Suite(.serialized) @MainActor struct GoingTests {
    @Test func aWindowIsNeverShownInTests() async {
        let s = await Stage(.ordinary())
        await s.press("cmd+n")
        #expect(s.app.windows.count == 2)
        #expect(s.app.windows.allSatisfy { !$0.window.isVisible })
    }
    @Test(arguments: ["list", "columns"]) func upSelectsTheFolderOneCameFrom(view: String) async {
        let s = await Stage(.ordinary(), config: "[list]\nview = \"\(view)\"", at: "Documents/Notes")
        await s.press("h")
        #expect(s.folder == "/Documents" && s.cursor == "Notes")
        await s.press("left")
        #expect(s.folder == "" && s.cursor == "Documents")
        await s.press("l l")
        #expect(s.folder == "/Documents/Notes" && s.cursor == "a.md")
        await s.press("l")
        #expect(s.folder == "/Documents/Notes", "a file is not a folder")
        await s.press("g d h")
        #expect(s.folder == "" && s.cursor == "Downloads", "also when it is not the first one")
    }
    @Test func backReturnsToTheSameItemAndPlace() async {
        let home = TestFolder()
        for i in 0..<300 { home.file("many/\(i).txt") }
        home.folder("many/999")
        let s = await Stage(home, at: "many")
        await s.press("G k k")
        let cursor = s.cursor, y = s.window.list.scroll.contentView.bounds.minY
        #expect(y > 1000)
        await s.press("g h ctrl+o")
        #expect(s.folder == "/many" && s.cursor == cursor)
        #expect(s.window.list.scroll.contentView.bounds.minY == y)
        await s.press("cmd+]")
        #expect(s.folder == "")
    }
    @Test func backPassesOverAFolderThatIsGone() async {
        let s = await Stage(.ordinary(), at: "Downloads")
        s.window.go(s.home.path + "/Empty"); await s.settle()
        s.window.go(s.home.path + "/Documents"); await s.settle()
        s.home.remove("Empty")
        await s.press("ctrl+o"); await s.settle()
        #expect(s.folder == "/Downloads")
    }
    @Test func aFolderThatIsNotThereChangesNothing() async {
        let s = await Stage(.ordinary(), at: "Documents")
        s.window.go(s.home.path + "/nowhere"); await s.settle()
        #expect(s.folder == "/Documents" && s.status.contains("no folder ~/nowhere"))
        s.home.file("Documents/new.txt")
        #expect(await s.until { s.rows.contains("new.txt") }, "and it is still watched")
    }
    @Test func theOldFolderStaysUntilTheNewOneIsRead() async {
        let s = await Stage(.ordinary(), at: "Documents")
        s.window.go(s.home.path + "/Downloads")
        #expect(s.folder == "/Documents" && s.rows.count == 2)
        await s.settle()
        #expect(s.folder == "/Downloads" && s.rows.count == 3)
    }
    @Test func aFolderWithoutPermissionSaysSo() async {
        let home = TestFolder.ordinary()
        home.folder("Locked"); home.mode("Locked", 0)
        defer { home.mode("Locked", 0o755) }
        let s = await Stage(home, at: "Locked")
        #expect(s.window.message.content?.title == "This folder can't be opened")
        home.mode("Locked", 0o755); home.file("Locked/in.txt")
        await s.press("R")
        #expect(s.rows == ["in.txt"] && s.window.message.content == nil)
    }
    @Test func aFolderDeletedWhileOpenLeadsToTheOneAbove() async {
        let s = await Stage(.ordinary(), at: "Documents/Notes")
        s.home.remove("Documents/Notes")
        #expect(await s.until { s.folder == "/Documents" })
    }
    @Test func typingAPath() async {
        let s = await Stage(.ordinary())
        await s.press(":")
        #expect(s.window.top.editing == .path)
        s.window.top.replaceTyped("~/Documents/plan.txt")
        await s.press("return"); await s.settle()
        #expect(s.folder == "/Documents" && s.cursor == "plan.txt")
        await s.press(": escape")
        #expect(s.window.top.editing == nil && s.folder == "/Documents")
    }
    /// The rest of the name is offered while it is typed, but not the first folder in the one that is complete.
    @Test func returnGoesToTheFolderThatWasTyped() async {
        for (keys, folder) in [("~ / D o c tab return", "/Documents"), ("~ / D o c u m e n t s / return", "/Documents"), ("~ / D o c return", "/Documents"), ("~ / D o c tab n return", "/Documents/Notes"), ("~ / D o c tab down return", "/Documents/Notes")] {
            let s = await Stage(.ordinary(), vim: false)
            s.haveBeen(in: "Documents")
            await s.press("cmd+l cmd+a")
            // What is offered comes a moment later.
            for key in keys.split(separator: " ") { await s.press(String(key)); try? await Task.sleep(for: .milliseconds(40)) }
            #expect(s.folder == folder, "\(keys): \(s.folder)")
        }
    }
    @Test func changesOnTheDiskKeepTheCursor() async {
        let s = await Stage(.ordinary(), at: "Downloads")
        await s.press("G")
        s.home.file("Downloads/abc.txt")
        #expect(await s.until { s.rows.count == 4 })
        #expect(s.cursor == "two.zip" && s.selected == ["two.zip"])
    }
}

@Suite(.serialized) @MainActor struct TabTests {
    @Test func closingTheLastTabClosesTheWindow() async {
        let s = await Stage(.ordinary())
        await s.press("t cmd+w")
        #expect(s.window.panes.count == 1 && s.app.windows.count == 1)
        await s.press("cmd+w")
        #expect(s.app.windows.isEmpty)
        #expect(s.app.applicationShouldTerminateAfterLastWindowClosed(NSApplication.shared))
    }
    @Test func aClosedTabComesBack() async {
        let s = await Stage(.ordinary(), at: "Downloads")
        await s.press("t j cmd+w")
        #expect(s.window.panes.count == 1)
        await s.press("cmd+shift+t")
        #expect(s.window.panes.count == 2 && s.folder == "/Downloads" && s.cursor == "three.jpg")
    }
    @Test func everyTabKeepsItsOwnPlace() async {
        let t = TestFolder.ordinary()
        // Behind the Library, which the program makes for its own files.
        t.file("zebra.txt")
        let s = await Stage(t, at: "Downloads")
        await s.press("j t g h G g t")
        #expect(s.folder == "/Downloads" && s.cursor == "three.jpg")
        await s.press("g t")
        #expect(s.folder == "" && s.cursor == "zebra.txt")
        await s.press("cmd+1")
        #expect(s.window.front == 0)
        await s.press("cmd+9")
        #expect(s.window.front == 1)
    }
    @Test func movingATab() async {
        let s = await Stage(.ordinary(), at: "Downloads")
        s.window.openTab(s.home.path + "/Documents", inFront: false)
        s.window.openTab(s.home.path + "/Empty", inFront: false)
        await s.settle()
        #expect(s.window.tabs.items.map(\.title) == ["Downloads", "Documents", "Empty"], "in the order in which they were opened")
        s.window.tabs.onMove(0, 2)
        #expect(s.window.tabs.items.map(\.title) == ["Documents", "Empty", "Downloads"] && s.window.front == 2)
        s.window.tabs.onMove(0, 1)
        #expect(s.window.front == 2 && s.folder == "/Downloads")
        s.window.closeTab(0)
        #expect(s.window.front == 1 && s.folder == "/Downloads")
    }
    @Test func closingATabBeforeTheOneInFront() async {
        let s = await Stage(.ordinary(), at: "Downloads")
        await s.press("t g o t g h g T")
        #expect(s.window.front == 1 && s.folder == "/Documents")
        s.window.closeTab(0)
        #expect(s.window.front == 0 && s.folder == "/Documents")
    }
}

@Suite(.serialized) @MainActor struct SelectingTests {
    @Test func theMarksStayWhileTheCursorMoves() async {
        let s = await Stage(.ordinary(), at: "Downloads")
        await s.press("s j s")
        #expect(s.selected == ["one.jpg", "two.zip"])
        await s.press("escape")
        #expect(s.selected == ["two.zip"])
    }
    @Test func sOnAMarkedOneTakesTheMarkAway() async {
        let s = await Stage(.ordinary(), at: "Downloads")
        await s.press("s s k s")
        #expect(s.selected == ["one.jpg"])
    }
    @Test func vSelectsWhileMoving() async {
        let s = await Stage(.ordinary(), at: "Downloads")
        await s.press("v j j")
        #expect(s.selected.count == 3)
        await s.press("v j")
        #expect(s.selected == ["two.zip"])
    }
    @Test func shiftAndPattern() async {
        let s = await Stage(.ordinary(), at: "Downloads")
        await s.press("shift+down")
        #expect(s.selected == ["one.jpg", "three.jpg"])
        await s.press("escape +")
        await s.press("*.jpg return")
        #expect(s.selected == ["one.jpg", "three.jpg"])
        await s.press("*")
        #expect(s.selected == ["two.zip"])
        await s.press("cmd+a")
        #expect(s.selected.count == 3 && s.status.hasPrefix("3 items  ·  3 selected  ·  6 bytes"))
    }
    @Test func theMouse() async {
        let s = await Stage(.ordinary(), at: "Downloads"), list = s.window.list
        s.window.rows(list, pressed: 0, [])
        s.window.rows(list, pressed: 2, .command)
        #expect(s.selected == ["one.jpg", "two.zip"])
        s.window.rows(list, pressed: 0, .shift)
        #expect(s.selected.count == 3)
        s.window.rows(list, pressed: 1, [])
        #expect(s.selected.count == 3, "a press on a selected item may be the beginning of a drag")
        s.window.rows(list, released: 1, [])
        #expect(s.selected == ["three.jpg"])
        s.window.rows(list, dragged: [])
        #expect(s.selected.isEmpty)
        s.window.rows(list, opened: 1)
        await s.settle()
        #expect(s.outside.notes == ["open \(s.home.path)/Downloads/three.jpg"])
    }
}

@Suite(.serialized) @MainActor struct FindingTests {
    @Test func filterThenEscape() async {
        let s = await Stage(.ordinary(), at: "Downloads")
        await s.press("G / jpg")
        #expect(s.rows == ["one.jpg", "three.jpg"] && s.status.hasPrefix("2 of 3 items"))
        await s.press("return")
        #expect(s.window.top.editing == nil && s.rows.count == 2)
        await s.press("j")
        #expect(s.cursor == "three.jpg", "after Return the letters are keys again")
        await s.press("escape")
        #expect(s.rows.count == 3 && s.cursor == "three.jpg")
    }
    @Test func searchBelowAndGoThere() async {
        let s = await Stage(.ordinary())
        s.haveBeen(in: "Documents")
        await s.press("F a.md return")
        #expect(s.rows == ["a.md"] && s.status.hasPrefix("1 found"))
        #expect(s.window.list.showsPlaces)
        await s.press("return")
        #expect(s.outside.notes == ["open \(s.home.path)/Documents/Notes/a.md"])
        await s.press("escape")
        #expect(s.pane.found == nil && s.rows.contains("Empty"))
    }
    @Test func theSameKeyAgainChangesBetweenBoth() async {
        let s = await Stage(.ordinary())
        s.haveBeen(in: "Documents")
        await s.press("cmd+f plan")
        #expect(s.rows.isEmpty && s.window.message.content?.button == "Search Subfolders")
        await s.press("cmd+f")
        #expect(s.rows == ["plan.txt"])
    }
    @Test func lettersGoToTheFieldAndCmdStaysACommand() async {
        let s = await Stage(.ordinary(), at: "Downloads")
        await s.press("/ jt")
        #expect(s.window.top.typed == "jt" && s.window.panes.count == 1)
        await s.press("cmd+t")
        #expect(s.window.panes.count == 2)
    }
    @Test(arguments: ["filter", "search"]) func typingRightAway(typing: String) async {
        let s = await Stage(.ordinary(), config: "[general]\ntyping = \"\(typing)\"", at: "Downloads", vim: false)
        await s.press("down")
        #expect(s.cursor == "three.jpg", "arrows still move")
        await s.press("two")
        #expect(s.rows == ["two.zip"] && s.window.top.typed == "two")
        #expect((s.pane.found != nil) == (typing == "search"))
    }
}

@Suite(.serialized) @MainActor struct LookingTests {
    @Test func columnsShowTheFolderUnderTheCursor() async {
        let s = await Stage(.ordinary(), config: "[list]\nview = \"columns\"", at: "Documents")
        func shown() -> [String] { s.window.columns.shownFolders.map { String($0.dropFirst(s.home.path.count)) } }
        #expect(shown() == ["", "/Documents", "/Documents/Notes"])
        await s.press("j")
        #expect(shown() == ["", "/Documents"])
        await s.press("k l")
        #expect(shown() == ["", "/Documents", "/Documents/Notes"] && s.folder == "/Documents/Notes")
        #expect(s.window.columns.active?.model === s.pane.model)
        let above = s.window.columns.rows(of: s.home.path + "/Documents")!.model
        #expect(above.cursor.map(above.name) == "Notes", "the way here is marked")
        s.window.go(s.home.path + "/Downloads"); await s.settle()
        let home = s.window.columns.rows(of: s.home.path)!.model
        #expect(home.cursor.map(home.name) == "Downloads")
        await s.press("g o l h h")
        #expect(shown() == ["", "/Documents"] && s.cursor == "Documents")
    }
    @Test func aClickInAnotherColumnGoesThere() async {
        let s = await Stage(.ordinary(), config: "[list]\nview = \"columns\"", at: "Documents/Notes")
        let home = s.window.columns.rows(of: s.home.path)!
        s.window.rows(home, pressed: 1, []); await s.settle()
        #expect(s.folder == "" && s.cursor == "Downloads")
    }
    @Test func hiddenFilesAndOrder() async {
        let s = await Stage(.ordinary(), at: "Documents")
        await s.press(".")
        #expect(s.rows == ["Notes", ".secret", "plan.txt"])
        await s.press("g d , s")
        #expect(s.rows == ["three.jpg", "two.zip", "one.jpg"])
        await s.press(", s")
        #expect(s.rows == ["one.jpg", "two.zip", "three.jpg"])
        await s.press("t")
        #expect(s.rows == ["one.jpg", "two.zip", "three.jpg"], "a new tab begins with the order chosen last")
    }
    @Test func anEmptyFolder() async {
        let s = await Stage(.ordinary(), at: "Empty")
        #expect(s.window.message.content?.title == "Folder Is Empty")
        for key in ["j", "k", "G", "l", "return", "s", "v", "shift+down", "cmd+a", "*", "cmd+c", "c", "O", "space", "ctrl+d", "T", "escape"] { await s.press(key) }
        #expect(s.folder == "/Empty")
    }
    @Test func narrowWindowsLeaveOutThePreviewFirst() async {
        let wide = await Stage(.ordinary())
        #expect(!wide.window.preview.isHidden && !wide.window.sidebar.scroll.isHidden)
        let middle = await Stage(.ordinary(), size: NSSize(width: 740, height: 500))
        #expect(middle.window.preview.isHidden && !middle.window.sidebar.scroll.isHidden)
        let narrow = await Stage(.ordinary(), size: NSSize(width: 500, height: 400))
        #expect(narrow.window.preview.isHidden && narrow.window.sidebar.scroll.isHidden)
    }
    @Test(arguments: [460, 500, 620, 740, 1000]) func nothingInTheTopRowOverlaps(width: Double) async {
        for keys in ["escape", "/", "/ jpg return", "/ jpg return :"] {
            let s = await Stage(.ordinary(), at: "Documents/Notes", size: NSSize(width: width, height: 400)), top = s.window.top
            await s.press(keys)
            let views = top.zones.first { $0.name == "List" }!.rect
            #expect(top.pathRect.isEmpty || top.pathRect.maxX < top.findRect.minX)
            #expect(top.findRect.maxX < views.minX && views.maxX < width)
            #expect(!top.pathRect.isEmpty || top.editing != .path, "one must see what one types")
            for zone in top.zones where zone.name == "Notes" { #expect(top.pathRect.contains(zone.rect)) }
        }
    }
    /// The title bar of macOS lies above our top row; clicks must still reach both.
    @Test func clicksInTheTopRowReachTheRightView() async {
        let s = await Stage(.ordinary()), window = s.window.window, frame = window.contentView!.superview!
        func hit(_ view: NSView, _ rect: CGRect) -> NSView? { frame.hitTest(frame.convert(CGPoint(x: rect.midX, y: rect.midY), from: view)) }
        for kind in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
            let button = window.standardWindowButton(kind)!
            #expect(hit(button, button.bounds) === button)
        }
        let top = s.window.top
        for zone in top.zones { #expect(hit(top, zone.rect) === top, "\(zone.name)") }
        #expect(hit(top, CGRect(x: 180, y: 26, width: 1, height: 1)) === top)
    }
    /// Real events of the mouse.
    @Test func clicking() async {
        let s = await Stage(.ordinary()), window = s.window.window
        func click(_ view: NSView, _ rect: CGRect, _ times: Int = 1) async {
            // A window that isn't shown takes no mouse events, so they go to the view that it would give them to.
            let point = view.convert(CGPoint(x: rect.midX, y: rect.midY), to: nil), frame = window.contentView!.superview!
            func event(_ type: NSEvent.EventType, _ n: Int) -> NSEvent {
                NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: n, pressure: 1)!
            }
            guard let target = frame.hitTest(frame.convert(point, from: nil)) else { return }
            for n in 1...times { target.mouseDown(with: event(.leftMouseDown, n)); target.mouseUp(with: event(.leftMouseUp, n)) }
            await s.settle()
        }
        func click(_ view: ZonedView, _ name: String) async {
            guard let zone = view.zones.first(where: { $0.name == name }) else { Issue.record("no \(name)"); return }
            await click(view, zone.rect)
        }
        await click(s.window.list, s.window.list.rect(1))
        #expect(s.cursor == "Downloads" && s.folder == "")
        await click(s.window.list, s.window.list.rect(1), 2)
        #expect(s.folder == "/Downloads")
        await click(s.window.header, "Sort by Size")
        #expect(s.rows.first == "three.jpg")
        await click(s.window.sidebar, "Documents")
        #expect(s.folder == "/Documents")
        await click(s.window.top, "Home")
        #expect(s.folder == "")
        await click(s.window.top, "Columns")
        #expect(s.pane.view == .columns)
        await click(s.window.tabs, s.window.tabs.zones.last!.rect)
        #expect(s.window.panes.count == 2)
        await click(s.window.top, "Filter This Folder")
        #expect(s.window.top.editing == .find)
    }
    @Test func thePreviewShowsText() async {
        let s = await Stage(.ordinary(), at: "Documents/Notes")
        #expect(s.window.preview.preview?.name == "a.md")
        #expect(s.window.preview.preview?.text?.first == "# a")
    }
    /// Everything that can be clicked says to screen readers what it is.
    @Test(arguments: ["", "columns", "filter", "keys"]) func everyZoneHasAName(state: String) async {
        let s = await Stage(.ordinary(), config: state == "columns" ? "[list]\nview = \"columns\"" : nil, at: "Documents")
        await s.press(state == "filter" ? "t / zzz" : state == "keys" ? "?" : "t")
        var count = 0
        func look(_ view: NSView) {
            for zone in (view as? ZonedView)?.zones ?? [] {
                count += 1
                #expect(!zone.name.trimmingCharacters(in: .whitespaces).isEmpty, "\(type(of: view)) at \(zone.rect)")
            }
            view.subviews.forEach(look)
        }
        look(s.window.window.contentView!)
        #expect(count > 15)
    }
}

@Suite(.serialized) @MainActor struct OutsideTests {
    @Test func whatIsAskedOfOthers() async {
        let s = await Stage(.ordinary(), at: "Documents")
        let path = s.home.path + "/Documents"
        await s.press("c p c n g f ! O ctrl+return")
        #expect(s.outside.notes == ["copy \(path)/Notes", "copy Notes", "reveal \(path)/Notes", "terminal \(path)"])
        #expect(s.app.popUpMenu?.levels[0].items.prefix(3).map(\.title) == ["Open", "Open in New Tab", "Open in New Window"])
        await s.press("cmd+q")
        #expect(s.outside.notes.last == "quit")
    }
    @Test func aNameCannotBecomeACommand() {
        let folder = "/x/$(touch y); rm -rf ~ \"'"
        #expect(Terminal.arguments(["/bin/term", "--dir", "{folder}", "--dir={folder}"], folder) == ["--dir", folder, "--dir=" + folder])
    }
    @Test func tooManyFilesAreNotOpenedAtOnce() async {
        let home = TestFolder()
        for i in 0..<31 { home.file("\(i).txt") }
        let s = await Stage(home)
        await s.press("cmd+a return")
        #expect(s.outside.notes.isEmpty && s.status.contains("The limit is 30"))
    }
}

@Suite(.serialized) @MainActor struct SettingsInUseTests {
    private let config = ".config/\(Product.command)/config.toml", colors = ".config/\(Product.command)/colors.toml"

    @Test func aSavedFileIsReadAgainEvenWhenItIsReplaced() async {
        let s = await Stage(.ordinary(), config: "[list]\nrow_height = 30")
        s.app.watchFiles()
        #expect(s.window.list.rowHeight == 30)
        // The way many editors save: a new file takes the place of the old one.
        s.home.file(".config/\(Product.command)/new", "[list]\nrow_height = 40")
        #expect(rename(s.home.path + "/.config/\(Product.command)/new", s.home.path + "/" + config) == 0)
        #expect(await s.until { s.window.list.rowHeight == 40 })
        s.home.file(colors, "accent = \"#ff0000\"")
        #expect(await s.until { s.app.look.palette[.accent].hex == "#ff0000" })
    }
    @Test func theSettingsFolderMayComeLater() async {
        let s = await Stage(.ordinary())
        s.app.watchFiles()
        s.home.file(config, "[list]\nrow_height = 40")
        #expect(await s.until { s.window.list.rowHeight == 40 })
        s.home.file(config, "[list]\nrow_height = 26")
        #expect(await s.until { s.window.list.rowHeight == 26 })
    }
    @Test func aMistakeKeepsTheLastSettingsAndSaysWhere() async {
        let s = await Stage(.ordinary(), config: "[list]\nrow_height = 40")
        s.home.file(config, "[list]\nrow_hight = 20")
        s.app.filesChanged()
        #expect(s.window.list.rowHeight == 40)
        #expect(s.status.hasPrefix("config.toml: line 2") && s.status.contains("row_height"))
        s.home.file(config, "[list]\nrow_height = 24")
        s.app.filesChanged()
        #expect(s.window.list.rowHeight == 24 && s.app.warning == nil)
    }
    @Test func ownKeysCountAtOnce() async {
        let s = await Stage(.ordinary(), at: "Downloads")
        s.home.file(config, "[keys]\ndown = \"n\"")
        s.app.filesChanged()
        await s.press("n")
        #expect(s.cursor == "three.jpg")
        await s.press("j")
        #expect(s.cursor == "three.jpg", "j has no meaning any more")
    }
    @Test func tabsAndWidthsAreRemembered() async {
        let home = TestFolder.ordinary()
        let s = await Stage(home, config: "[general]\nstart_in = \"last\"", at: "Downloads")
        s.window.openTab(home.path + "/Documents", inFront: true); await s.settle()
        s.app.change { $0.previewWidth = 333 }
        #expect(s.window.preview.frame.width == 333)
        s.app.applicationWillTerminate(Notification(name: NSApplication.willTerminateNotification))
        let next = App(Surroundings(["HOME": home.path]), Outside())
        next.openFirstWindow()
        #expect(next.windows[0].panes.map(\.folder) == [home.path + "/Downloads", home.path + "/Documents"] && next.windows[0].front == 1)
        #expect(next.settings.previewWidth == 333)
    }
    @Test func pins() async {
        let s = await Stage(.ordinary(), at: "Documents")
        await s.press("m")
        #expect(s.home.text(".config/\(Product.command)/pins.txt")?.contains("~/Documents/Notes") == true)
        #expect(s.window.sidebar.rows.contains { $0.place.title == "Notes" })
        await s.press("m")
        #expect(!s.window.sidebar.rows.contains { $0.place.title == "Notes" })
    }

    /// A field draws its text at its upper edge, so it must be as high as one line, in the middle of its box.
    @Test(arguments: ["", "Menlo", "Zapfino", "CaskaydiaMono Nerd Font Mono"]) func whatIsTypedAtTheTopStandsInTheMiddle(font: String) async throws {
        let s = await Stage(.ordinary(), config: "[look]\nfont = \"\(font)\"\nfont_size = 14\n")
        for command in [Command.filter, .search, .edit_path] {
            s.window.run(command)
            let field = try #require(s.window.top.subviews.compactMap { $0 as? NSTextField }.first)
            let line = try #require(field.cell?.cellSize.height)
            #expect(abs(field.frame.height - line) <= 1 && abs(field.frame.midY - 27) <= 1, "\(font) \(command): \(field.frame), a line is \(line)")
            s.window.top.stopEditing()
        }
    }
}
