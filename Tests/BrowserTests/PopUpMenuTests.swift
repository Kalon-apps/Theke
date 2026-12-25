import AppKit
import BrowserCore
import TestFolders
import Testing
@testable import Browser

/// The menus the program draws itself, used with the pointer and the keys. None is shown: the events go to them directly.
@Suite(.serialized) @MainActor struct PopUpMenuTests {
    /// What was chosen.
    final class Notes { var all: [String] = [] }
    private let notes = Notes()
    private func line(_ title: String, isEnabled: Bool = true, isOn: Bool = false) -> MenuLine { MenuLine(title, isOn: isOn, isEnabled: isEnabled) { [notes] in notes.all.append(title) } }
    /// Open, Rename, Away (can't be used) | More > (One, Two > (Deep)), Remove
    private func menu() -> NSMenu {
        let two = NSMenu.line("Two", .make("", [line("Deep")]))
        return .make("", [line("Open"), line("Rename"), line("Away", isEnabled: false), nil, NSMenu.line("More", .make("", [line("One"), two])), line("Remove", isOn: true)])
    }
    private func open(_ s: Stage, _ menu: NSMenu? = nil, at: CGPoint = CGPoint(x: 400, y: 600), isPressed: Bool = false) -> PopUpMenu {
        let view = s.window.root, inWindow = s.window.window.convertPoint(fromScreen: at)
        s.app.popUp(menu ?? self.menu(), around: CGRect(origin: view.convert(inWindow, from: nil), size: .zero), in: view, isPressed: isPressed)
        return s.app.popUpMenu!
    }
    private func mouse(_ kind: NSEvent.EventType, _ at: CGPoint, _ m: PopUpMenu) -> Bool {
        m.handle(NSEvent.mouseEvent(with: kind, location: at, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!)
    }
    private func keys(_ text: String, _ m: PopUpMenu, _ s: Stage) { for key in text.split(separator: " ") { #expect(m.handle(Press.event(KeyChord(String(key))!, in: s.window.window)!), "no key gets past an open menu") } }
    private func middle(_ m: PopUpMenu, _ level: Int, _ title: String) -> CGPoint {
        let view = m.levels[level], r = view.placeOnScreen(view.items.firstIndex { $0.title == title }!)
        return CGPoint(x: r.midX, y: r.midY)
    }
    private func lit(_ m: PopUpMenu) -> [String?] { m.levels.map { view in view.lit.map { view.items[$0].title } } }

    // MARK: Pointer

    @Test func aClickRunsAnEntryAndClosesTheMenu() async {
        let s = await Stage(vim: false), m = open(s)
        #expect(m.levels[0].place.origin.x == 400 && m.levels[0].place.maxY == 600 && m.levels[0].items.count == 6)
        _ = mouse(.mouseMoved, middle(m, 0, "Rename"), m)
        #expect(lit(m) == ["Rename"])
        #expect(mouse(.leftMouseDown, middle(m, 0, "Rename"), m) && notes.all.isEmpty)
        #expect(mouse(.leftMouseUp, middle(m, 0, "Rename"), m))
        #expect(notes.all == ["Rename"] && !m.isOpen && s.app.popUpMenu == nil)
    }
    @Test func whatCantBeUsedDoesNothing() async {
        let s = await Stage(vim: false), m = open(s)
        for at in [middle(m, 0, "Away"), CGPoint(x: middle(m, 0, "Away").x, y: middle(m, 0, "Away").y - m.levels[0].rect(2).height * 0.7)] {
            _ = mouse(.mouseMoved, at, m)
            #expect(lit(m) == [nil])
            _ = mouse(.leftMouseDown, at, m); _ = mouse(.leftMouseUp, at, m)
        }
        #expect(notes.all.isEmpty && m.isOpen)
    }
    @Test func pressDragAndRelease() async {
        let s = await Stage(vim: false), at = CGPoint(x: 400, y: 600), m = open(s, at: at, isPressed: true)
        func hold() async { try? await Task.sleep(for: .seconds(PopUpMenu.click + 0.02)) }
        await hold()
        _ = mouse(.rightMouseDragged, middle(m, 0, "Open"), m)
        #expect(lit(m) == ["Open"])
        _ = mouse(.rightMouseUp, middle(m, 0, "Open"), m)
        #expect(notes.all == ["Open"] && !m.isOpen)
        // Let go beside it, nothing happens.
        let other = open(s, at: at, isPressed: true)
        await hold()
        _ = mouse(.rightMouseDragged, CGPoint(x: 300, y: 700), other); _ = mouse(.rightMouseUp, CGPoint(x: 300, y: 700), other)
        #expect(notes.all == ["Open"] && !other.isOpen)
    }
    /// At the end of the screen the menu opens under the pointer. A plain click must not run what happens to be there.
    @Test func theReleaseOfTheOpeningClickRunsNothing() async {
        let s = await Stage(vim: false), at = CGPoint(x: 400, y: 120)
        var screen = s.outside.screenOfTests
        screen.size.height = 200 - screen.minY
        s.outside.screenOfTests = screen
        let m = open(s, at: at, isPressed: true)
        #expect(m.levels[0].place.contains(at))
        _ = mouse(.rightMouseDragged, CGPoint(x: 401, y: 119), m); _ = mouse(.rightMouseUp, CGPoint(x: 401, y: 119), m)
        #expect(m.isOpen && notes.all.isEmpty)
        _ = mouse(.leftMouseDown, middle(m, 0, "Open"), m); _ = mouse(.leftMouseUp, middle(m, 0, "Open"), m)
        #expect(notes.all == ["Open"])
    }
    /// A hand that moves while it clicks chooses nothing either.
    @Test func aQuickClickThatSlipsRunsNothing() async {
        let s = await Stage(vim: false), m = open(s, isPressed: true)
        _ = mouse(.rightMouseDragged, middle(m, 0, "Open"), m); _ = mouse(.rightMouseUp, middle(m, 0, "Open"), m)
        #expect(m.isOpen && notes.all.isEmpty)
    }
    @Test func aClickOutsideOnlyClosesIt() async throws {
        let s = await Stage(.ordinary(), at: "Downloads", vim: false), before = s.selected, m = open(s)
        let row = s.window.list.convert(s.window.list.rect(2), to: nil), at = s.window.window.convertPoint(toScreen: CGPoint(x: row.midX, y: row.midY))
        #expect(!m.levels[0].place.contains(at))
        #expect(mouse(.leftMouseDown, at, m) && !m.isOpen && s.app.popUpMenu == nil)
        // The rest of this press belongs to it as well; the next one doesn't.
        #expect(mouse(.leftMouseDragged, at, m) && mouse(.leftMouseUp, at, m) && !mouse(.leftMouseDown, at, m))
        #expect(notes.all.isEmpty && s.selected == before)
    }
    /// The next menu opens with one click, not with two.
    @Test func theRightButtonOutsideOpensTheNextMenu() async {
        let s = await Stage(vim: false), at = CGPoint(x: 300, y: 700)
        for control in [false, true] {
            let m = open(s), event = NSEvent.mouseEvent(with: control ? .leftMouseDown : .rightMouseDown, location: at, modifierFlags: control ? .control : [], timestamp: 0, windowNumber: 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
            #expect(!m.handle(event) && !m.isOpen, "the window gets it")
            #expect(!mouse(.rightMouseUp, at, m))
        }
    }
    @Test func aSubmenuOpensAfterAPause() async {
        let s = await Stage(vim: false), m = open(s), more = middle(m, 0, "More")
        _ = mouse(.mouseMoved, more, m)
        #expect(m.levels.count == 1, "not at once")
        #expect(await s.until { m.levels.count == 2 })
        #expect(lit(m) == ["More", nil] && m.levels[1].items.map(\.title) == ["One", "Two"])
        #expect(m.levels[1].place.minX >= m.levels[0].place.maxX - 2)
        _ = mouse(.mouseMoved, middle(m, 1, "Two"), m)
        #expect(await s.until { m.levels.count == 3 })
        #expect(lit(m) == ["More", "Two", nil])
        // Back in the first menu, on another entry above.
        _ = mouse(.mouseMoved, middle(m, 0, "Open"), m)
        #expect(lit(m) == ["Open"])
        // Pressed, it opens without a pause.
        _ = mouse(.leftMouseDown, more, m); _ = mouse(.leftMouseUp, more, m)
        #expect(m.levels.count == 2)
        _ = mouse(.leftMouseUp, middle(m, 1, "One"), m)
        #expect(notes.all == ["One"])
    }
    /// From the first menu of three to an entry of the second, over the entries below its own.
    @Test func movingAcrossWithThreeMenusOpen() async {
        let s = await Stage(vim: false), m = open(s), more = middle(m, 0, "More")
        keys("m right down right", m, s)
        #expect(m.levels.count == 3)
        _ = mouse(.mouseMoved, more, m)
        let goal = middle(m, 1, "Two")
        for part in stride(from: 0.1, through: 1, by: 0.1) { _ = mouse(.mouseMoved, CGPoint(x: more.x + (goal.x - more.x) * part, y: more.y + (goal.y - more.y) * part), m) }
        #expect(lit(m).prefix(2) == ["More", "Two"])
    }
    @Test func aPointerThatOnlyPassesOpensNoSubmenu() async {
        let s = await Stage(vim: false), m = open(s)
        _ = mouse(.mouseMoved, middle(m, 0, "More"), m); _ = mouse(.mouseMoved, middle(m, 0, "Remove"), m)
        try? await Task.sleep(for: .seconds(PopUpMenu.pause + 0.1))
        #expect(m.levels.count == 1 && lit(m) == ["Remove"])
    }
    /// The way into a submenu leads over the entries below. They must not take it away.
    @Test func movingAcrossIntoASubmenu() async {
        let s = await Stage(vim: false), m = open(s), more = middle(m, 0, "More")
        _ = mouse(.mouseMoved, more, m)
        #expect(await s.until { m.levels.count == 2 })
        let goal = middle(m, 1, "Two"), steps = 12
        for i in 1...steps {
            let part = CGFloat(i) / CGFloat(steps)
            _ = mouse(.mouseMoved, CGPoint(x: more.x + (goal.x - more.x) * part, y: more.y + (goal.y - more.y) * part - 1), m)
            #expect(m.levels.count >= 2, "step \(i)")
        }
        #expect(lit(m).prefix(2) == ["More", "Two"])
        // Who stays on an entry on the way means that one.
        let on = middle(m, 0, "Remove")
        _ = mouse(.mouseMoved, more, m); _ = mouse(.mouseMoved, CGPoint(x: on.x + 30, y: on.y), m)
        #expect(await s.until { m.levels.count == 1 && lit(m) == ["Remove"] })
        // Straight down is no way to it.
        _ = mouse(.mouseMoved, more, m)
        #expect(await s.until { m.levels.count == 2 })
        _ = mouse(.mouseMoved, CGPoint(x: more.x, y: on.y), m)
        #expect(lit(m) == ["Remove"])
    }

    // MARK: Keys

    @Test func arrowsGoRoundAndPassWhatCantBeUsed() async {
        let s = await Stage(vim: false), m = open(s)
        keys("down", m, s); #expect(lit(m) == ["Open"])
        keys("down down", m, s); #expect(lit(m) == ["More"], "over the one that can't be used and the line")
        keys("up", m, s); #expect(lit(m) == ["Rename"])
        keys("end", m, s); #expect(lit(m) == ["Remove"])
        keys("down", m, s); #expect(lit(m) == ["Open"])
        keys("up", m, s); #expect(lit(m) == ["Remove"])
        keys("home return", m, s)
        #expect(notes.all == ["Open"] && !m.isOpen)
    }
    @Test func rightAndLeftGoInAndOutOfSubmenus() async {
        let s = await Stage(vim: false), m = open(s)
        keys("right left", m, s); #expect(m.isOpen && lit(m) == [nil])
        keys("m right", m, s); #expect(lit(m) == ["More", "One"])
        keys("down right", m, s); #expect(lit(m) == ["More", "Two", "Deep"])
        keys("left", m, s); #expect(lit(m) == ["More", "Two"])
        keys("left left", m, s); #expect(lit(m) == ["More"])
        keys("return", m, s); #expect(lit(m) == ["More", "One"], "Return opens it, too")
        keys("space", m, s); #expect(notes.all == ["One"])
        let again = open(s)
        keys("m right escape", again, s)
        #expect(!again.isOpen && notes.all == ["One"], "Esc closes all of it")
    }
    @Test func lettersJumpToAnEntry() async {
        let s = await Stage(vim: false), m = open(s)
        s.outside.typingTime = 60
        keys("r", m, s); #expect(lit(m) == ["Rename"])
        keys("e", m, s); s.outside.typingTime = 0
        keys("m", m, s); #expect(lit(m) == ["Remove"])
        keys("r", m, s); #expect(lit(m) == ["Rename"], "the next one, round the end")
        keys("a", m, s); #expect(lit(m) == ["Rename"], "not one that can't be used")
        keys("x", m, s); #expect(m.isOpen && lit(m) == ["Rename"])
        #expect(notes.all.isEmpty)
    }
    /// Such as “Get Info”.
    @Test func aSpaceCanBelongToAName() async {
        let s = await Stage(vim: false), m = open(s, .make("", [line("Get"), line("Get Info"), line("Go")]))
        s.outside.typingTime = 60
        keys("g e t space i", m, s); #expect(lit(m) == ["Get Info"] && notes.all.isEmpty)
        keys("space", m, s); #expect(notes.all == ["Get Info"])
    }
    @Test func theShortcutOfAnEntryRunsIt() async {
        let s = await Stage.changing(.ordinary(), at: "Downloads", vim: false)
        s.window.run(.show_menu)
        let m = s.app.popUpMenu!
        keys("cmd+t", m, s)
        #expect(m.isOpen && s.window.panes.count == 1, "one that isn't in the menu does nothing")
        keys("cmd+alt+c", m, s)
        #expect(!m.isOpen && s.outside.notes == ["copy \(s.home.path)/Downloads/one.jpg"])
    }

    // MARK: What closes it

    @Test func itClosesWithWhatIsBehindIt() async {
        let s = await Stage(vim: false), center = NotificationCenter.default
        for (name, object) in [(NSWindow.didResignKeyNotification, s.window.window as Any), (NSApplication.didResignActiveNotification, NSApp as Any), (NSWindow.willCloseNotification, s.window.window as Any), (NSMenu.didBeginTrackingNotification, NSMenu() as Any)] {
            let m = open(s)
            center.post(name: NSWindow.didResignKeyNotification, object: NSWindow())
            #expect(m.isOpen, "another window doesn't matter")
            // The last one of the window itself would take the whole stage down, so only the menu hears it.
            if name == NSWindow.willCloseNotification { s.window.window.delegate = nil }
            center.post(name: name, object: object)
            #expect(!m.isOpen && s.app.popUpMenu == nil, "\(name.rawValue)")
        }
    }
    @Test func scrollingBehindItClosesIt() async {
        let s = await Stage(vim: false)
        func scroll(_ y: Int32, _ at: CGPoint, _ m: PopUpMenu, momentum: Int64 = 0) {
            let made = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: y, wheel2: 0, wheel3: 0)!
            made.setIntegerValueField(.scrollWheelEventMomentumPhase, value: momentum)
            #expect(m.handle(ScrolledEvent.at(at, NSEvent(cgEvent: made)!)))
        }
        let m = open(s), outside = CGPoint(x: 200, y: 300)
        scroll(1, outside, m); #expect(m.isOpen, "two fingers that only touch")
        scroll(40, outside, m, momentum: 2); #expect(m.isOpen, "the end of a scroll from before")
        scroll(20, middle(m, 0, "Open"), m); #expect(m.isOpen)
        scroll(20, outside, m); #expect(!m.isOpen)
    }
    @Test func newColoursCloseIt() async {
        let s = await Stage(vim: false), m = open(s)
        s.window.run(.bigger)
        #expect(!m.isOpen && s.app.popUpMenu == nil)
    }
    @Test func theSameSettingsReadAgainLeaveItOpen() async {
        let s = await Stage(vim: false), m = open(s)
        s.app.filesChanged()
        #expect(m.isOpen)
    }
    @Test func onlyOneIsOpen() async {
        let s = await Stage(vim: false), first = open(s), second = open(s)
        #expect(!first.isOpen && second.isOpen && s.app.popUpMenu === second)
    }

    /// What the pointer began a moment ago doesn't undo what the keys did since.
    @Test func theKeysWinOverAPointerThatRests() async {
        let s = await Stage(vim: false), m = open(s), more = middle(m, 0, "More")
        _ = mouse(.mouseMoved, more, m)
        #expect(await s.until { m.levels.count == 2 })
        _ = mouse(.mouseMoved, CGPoint(x: m.levels[0].place.maxX - 10, y: middle(m, 0, "Remove").y), m)
        #expect(lit(m) == ["More", nil], "it may be on its way into the submenu")
        keys("right down", m, s)
        try? await Task.sleep(for: .seconds(PopUpMenu.rest + 0.1))
        #expect(lit(m) == ["More", "Two"])
    }
    @Test func leftClosesASubmenuThePointerOpened() async {
        let s = await Stage(vim: false), m = open(s)
        _ = mouse(.mouseMoved, middle(m, 0, "More"), m)
        #expect(await s.until { m.levels.count == 2 })
        keys("left", m, s)
        #expect(lit(m) == ["More"])
    }

    // MARK: Longer than the screen

    /// An entry lies under the sign that there are more; nobody sees it.
    @Test func aClickOnTheSignRunsNothing() async {
        let s = await Stage(vim: false), m = open(s, .make("", (1...100).map { line("Entry \($0)") })), view = m.levels[0]
        let sign = CGPoint(x: view.place.midX, y: view.place.minY + 8)
        _ = mouse(.mouseMoved, sign, m); _ = mouse(.leftMouseDown, sign, m); _ = mouse(.leftMouseUp, sign, m)
        #expect(notes.all.isEmpty && m.isOpen)
        // At the end the sign is gone, and what is under the pointer is marked.
        view.scroll(by: 1e6); view.scroll(by: -30)
        _ = mouse(.mouseMoved, sign, m)
        #expect(await s.until { lit(m) == ["Entry 100"] })
    }

    @Test func aLongMenuScrolls() async {
        let s = await Stage(vim: false), m = open(s, .make("", (1...100).map { line("Entry \($0)", isOn: $0 == 60) }))
        let view = m.levels[0], screen = s.outside.screenOfTests
        #expect(view.place.height == screen.height && screen.contains(view.place))
        func isSeen(_ i: Int) -> Bool { screen.contains(view.placeOnScreen(i)) && view.rect(i).minY >= 0 }
        #expect(isSeen(59), "it begins where the mark is")
        keys("home", m, s); #expect(view.offset == 0 && isSeen(0) && !isSeen(99))
        keys("end", m, s); #expect(isSeen(99) && !isSeen(0))
        keys("pageup", m, s); #expect(view.lit! < 90 && view.lit! > 50 && isSeen(view.lit!))
        keys("home", m, s)
        // The pointer at the lower end moves it on.
        _ = mouse(.mouseMoved, CGPoint(x: view.place.midX, y: view.place.minY + 3), m)
        #expect(await s.until { view.offset > 60 })
        _ = mouse(.mouseMoved, CGPoint(x: view.place.midX, y: view.place.midY), m)
        let now = view.offset
        try? await Task.sleep(for: .milliseconds(150))
        #expect(view.offset == now, "and stops")
        view.scroll(by: 1e6); #expect(isSeen(99))
        view.scroll(by: -1e6); #expect(view.offset == 0)
    }

    // MARK: In the program

    private func press(_ kind: NSEvent.EventType, _ at: CGPoint, in view: NSView, _ flags: NSEvent.ModifierFlags = []) {
        let window = view.window!
        window.sendEvent(NSEvent.mouseEvent(with: kind, location: view.convert(at, to: nil), modifierFlags: flags, timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!)
    }
    private func titles(_ s: Stage) -> [String] { s.app.popUpMenu?.levels[0].items.map(\.title) ?? [] }

    @Test func theRightButtonOpensItEverywhere() async throws {
        let s = await Stage.changing(.ordinary(), at: "Downloads", vim: false), list = s.window.list
        let row = list.rect(2)
        press(.rightMouseDown, CGPoint(x: row.midX, y: row.midY), in: list)
        #expect(s.selected == ["two.zip"] && titles(s).contains("Extract Here"), "\(titles(s))")
        let at = s.window.window.convertPoint(toScreen: list.convert(CGPoint(x: row.midX, y: row.midY), to: nil))
        #expect(s.app.popUpMenu?.levels[0].place.minX == at.x)
        press(.leftMouseDown, CGPoint(x: row.midX, y: row.maxY + 80), in: list, .control)
        #expect(titles(s).contains("New Folder"), "with Ctrl, on the empty space")
        let place = s.window.sidebar.zones.first { $0.name == "Documents" }!.rect
        press(.rightMouseDown, CGPoint(x: place.midX, y: place.midY), in: s.window.sidebar)
        #expect(titles(s).prefix(2) == ["Open", "Open in New Tab"])
        press(.rightMouseDown, CGPoint(x: 40, y: 10), in: s.window.header)
        #expect(titles(s).contains("Size") && titles(s).contains("Kind"))
        s.app.popUpMenu?.close()
        press(.rightMouseDown, CGPoint(x: 300, y: 10), in: s.window.top)
        #expect(s.app.popUpMenu == nil, "nothing there has a menu")
    }
    @Test func aTextHasItsMenuAndKeepsTheKeys() async throws {
        let s = await Stage.changing(.ordinary(), at: "Downloads", vim: false)
        await s.press("cmd+r")
        let text = try #require(s.window.window.firstResponder as? NSTextView)
        text.selectedRange = NSRange(location: 0, length: 2)
        press(.rightMouseDown, CGPoint(x: 3, y: 5), in: text)
        #expect(titles(s) == ["Cut", "Copy", "Paste", "", "Select All"])
        let m = try #require(s.app.popUpMenu)
        #expect(m.levels[0].items[0].isEnabled)
        keys("s return", m, s)
        #expect(s.window.window.firstResponder === text && text.selectedRange.length == (text.string as NSString).length && s.window.renaming != nil)
        text.selectedRange = NSRange(location: 1, length: 0)
        press(.rightMouseDown, CGPoint(x: 3, y: 5), in: text)
        #expect(s.app.popUpMenu?.levels[0].items.map(\.isEnabled) == [true, true, true, false, true], "\(titles(s))")
        #expect((text.string as NSString).substring(with: text.selectedRange).hasPrefix("one"), "the word under the pointer")
        keys("escape", s.app.popUpMenu!, s)
        // Behind the text there is no word, only the place to paste.
        press(.rightMouseDown, CGPoint(x: text.bounds.maxX - 1, y: 5), in: text)
        #expect(s.app.popUpMenu?.levels[0].items.map(\.isEnabled) == [false, false, true, false, true], "\(titles(s))")
        keys("escape", s.app.popUpMenu!, s)
        #expect(s.window.window.firstResponder === text && text.selectedRange == NSRange(location: (text.string as NSString).length, length: 0))
    }
    @Test func theDropDownsOfTheSettings() async {
        let s = await Stage(.ordinary(), config: "[look]\nfont_size = 13\n", vim: false)
        s.openSettings("look")
        s.pressPart("look.font", s.settings.list.parts(of: "look.font")[0].part.name)
        let m = s.app.popUpMenu
        #expect((m?.levels[0].items.count ?? 0) > 20)
        #expect(s.app.popUpMenu?.levels[0].place.width ?? 999 < 500)
        m?.close()
    }
    @Test func shortcutsStandInWords() async {
        let s = await Stage.changing(.ordinary(), at: "Downloads", vim: false)
        s.window.run(.show_menu)
        func shortcut(_ title: String) -> String? { s.app.popUpMenu?.levels[0].items.first { $0.title == title }?.shortcut }
        #expect(shortcut("Rename") == "Cmd + R" && shortcut("Move to Trash") == "Cmd + Backspace" && shortcut("Get Info") == "Cmd + I")
        let vim = await Stage.changing(.ordinary(), at: "Downloads")
        vim.window.run(.show_menu)
        let line = vim.app.popUpMenu?.levels[0].items.first { $0.title == "Copy" } as? MenuLine
        #expect(line?.shortcut == vim.app.keyMap.keys(for: .copy_files).first?.spelled && line?.shortcut?.contains("Cmd") == false, "the first one on the page of shortcuts")
    }

    @Test(arguments: [9, 14, 24]) func nothingIsCutWithAnyFont(size: Int) async {
        let s = await Stage.changing(.ordinary(), config: "[look]\nfont_size = \(size)\nfont = \"Menlo\"\n", at: "Downloads", vim: false)
        s.window.run(.show_menu)
        let view = s.app.popUpMenu!.levels[0]
        func wide(_ text: String, _ font: TextFont) -> CGFloat { s.app.look.lines.line(text, .init(font: font, role: .text)).width }
        for item in view.items { #expect(wide(item.title, .normal) + 16 + wide(item.shortcut ?? "", .small) + 2 * view.padding <= view.place.width, "\(item.title)") }
        // A name that never ends doesn't make a menu as wide as the screen.
        s.app.popUp(.make("", [line(String(repeating: "long ", count: 200))]), around: .zero, in: s.window.root)
        #expect(s.app.popUpMenu!.levels[0].place.width < 900)
    }
    /// What it costs to open the largest menu, drawn once, beside what macOS needs only to measure its own.
    @Test func itOpensAtOnce() async {
        let s = await Stage.changing(.ordinary(), at: "Downloads", vim: false)
        func middle(_ act: () -> Void) -> Double {
            let all = (0..<21).map { _ in autoreleasepool { let began = DispatchTime.now(); act(); return Double(DispatchTime.now().uptimeNanoseconds - began.uptimeNanoseconds) / 1e6 } }
            return all.sorted()[10]
        }
        let content = middle { _ = s.window.menuForRows() }
        let own = middle {
            s.window.run(.show_menu)
            let view = s.app.popUpMenu!.levels[0]
            view.cacheDisplay(in: view.bounds, to: view.bitmapImageRepForCachingDisplay(in: view.bounds)!)
            s.app.popUpMenu!.close()
        }
        let system = middle { _ = s.window.menuForRows().size }
        print(String(format: "menu of a file: its content %.1f ms, with our own drawing %.1f ms, measured by macOS %.1f ms", content, own, system))
        #expect(own < 100)
        #expect(s.app.popUpMenu == nil && !NSApp.windows.contains { $0 is MenuPanel && $0.isVisible })
    }
    @Test func nothingOfItStaysInMemory() async {
        let s = await Stage(vim: false)
        weak var menu: PopUpMenu?, view: MenuView?, panel: NSWindow?
        autoreleasepool {
            let m = open(s)
            keys("m right", m, s)
            (menu, view, panel) = (m, m.levels[1], m.levels[0].window)
            m.close()
        }
        #expect(await s.until { menu == nil && view == nil && panel == nil })
    }

    /// macOS gives some entries a picture in one color, which has to be seen on a dark menu too, and in its own shape.
    @Test func aPictureOfOneColorHasTheColorOfTheText() async throws {
        let s = await Stage(vim: false), entry = line(""), wide = NSImage(size: NSSize(width: 32, height: 8), flipped: false) { NSColor.black.setFill(); $0.fill(); return true }
        wide.isTemplate = true
        entry.image = wide
        let view = open(s, .make("", [entry])).levels[0], r = view.rect(0)
        let drawn = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: drawn)
        let scale = CGFloat(drawn.pixelsWide) / view.bounds.width
        func light(_ dy: CGFloat) -> CGFloat { drawn.colorAt(x: Int((view.padding + 17) * scale), y: Int((r.midY + dy) * scale))?.usingColorSpace(.sRGB)?.brightnessComponent ?? 0 }
        #expect(light(0) > 0.6, "in the middle of the picture")
        #expect(light(6) < 0.3, "it is not as high as it is wide")
    }

    @Test func aMarkAndAPictureStandSideBySide() async {
        let s = await Stage(vim: false), picture = NSImage(size: NSSize(width: 16, height: 16), flipped: false) { NSColor.red.setFill(); $0.fill(); return true }
        func width(isOn: Bool, _ image: NSImage?) -> CGFloat {
            let entry = line("The usual program of this kind", isOn: isOn)
            entry.image = image
            return open(s, .make("", [entry])).levels[0].place.width
        }
        let plain = width(isOn: false, nil), one = width(isOn: true, nil) - plain
        #expect(one > 16 && width(isOn: false, picture) - plain == one && width(isOn: true, picture) - plain == 2 * one)
    }

    // MARK: Services

    /// macOS gives some of them a key; it stands there in words like ours.
    @Test func theKeyOfAServiceStandsInWords() async {
        let s = await Stage(vim: false), service = NSMenuItem(title: "Send", action: #selector(NSResponder.selectAll(_:)), keyEquivalent: "N")
        let m = open(s, .make("", [service, line("Other")])), said = m.levels[0].entry(0)?.accessibilityLabel()
        #expect(said == "Send, Shift + Cmd + N")
    }

    /// Only macOS knows them, so the menu is filled when it is opened.
    @Test func servicesAreAskedForWhenTheyAreOpened() async throws {
        let s = await Stage.changing(.ordinary(), at: "Downloads", vim: false)
        s.outside.fillServices = { [notes] menu in notes.all.append("asked"); menu.addItem(line("Send to Somebody")) }
        s.window.run(.show_menu)
        let m = try #require(s.app.popUpMenu)
        #expect(notes.all.isEmpty && titles(s).contains("Services"))
        keys("s e r v right", m, s)
        #expect(notes.all == ["asked"] && lit(m).last == "Send to Somebody")
        keys("return", m, s)
        #expect(notes.all == ["asked", "Send to Somebody"])
    }
    /// macOS looks for them while other things go on.
    @Test func closedWhileItLooksForServices() async throws {
        let s = await Stage.changing(.ordinary(), at: "Downloads", vim: false)
        s.outside.fillServices = { [notes] menu in s.app.popUpMenu?.close(); notes.all.append("asked"); menu.addItem(line("Send to Somebody")) }
        s.window.run(.show_menu)
        let m = try #require(s.app.popUpMenu)
        keys("s e r v right", m, s)
        #expect(notes.all == ["asked"] && !m.isOpen && s.app.popUpMenu == nil)
    }
    /// The way that is used in the program. Without a window in front macOS says that there are none, but it says so.
    @Test func macOSFillsTheMenuOfServices() async {
        NSApp.servicesMenu = NSMenu()
        let menu = ServicesMenu(RealOutside())
        menu.menuNeedsUpdate(menu)
        #expect(menu.items.contains { !$0.isHidden && $0.action != nil })
        #expect(NSApp.servicesMenu !== menu)
        // In an open menu, which goes away when a menu of macOS opens.
        let s = await Stage.changing(.ordinary(), at: "Downloads", vim: false)
        s.outside.fillServices = { RealOutside().fill($0) }
        s.window.run(.show_menu)
        let m = s.app.popUpMenu!
        keys("s e r v right", m, s)
        #expect(m.levels.count == 2 && m.levels[1].items.contains { $0.isEnabled }, "\(m.levels.last?.items.map(\.title) ?? [])")
    }

    // MARK: Screen readers

    @Test func screenReadersCanAskForTheMenuOfAFile() async throws {
        let s = await Stage.changing(.ordinary(), at: "Downloads", vim: false)
        let row = try #require((s.window.list.accessibilityChildren() as? [NSAccessibilityElement])?.last)
        #expect(row.accessibilityPerformShowMenu() && s.selected == ["two.zip"] && titles(s).contains("Extract Here"))
        s.app.popUpMenu?.close()
        #expect(s.window.list.accessibilityPerformShowMenu() && titles(s).contains("Rename"))
    }
    @Test func screenReadersFindAMenu() async throws {
        let s = await Stage.changing(.ordinary(), at: "Downloads", vim: false)
        let some = MenuLine(.show_info, s.app, isOn: true) { [notes] in notes.all.append("info") }
        let m = open(s, .make("Things", [line("Away", isEnabled: false), nil, some, NSMenu.line("More", .make("", [line("One")])), NSMenuItem.sectionHeader(title: "Heading")]))
        let view = m.levels[0], all = try #require(view.accessibilityChildren() as? [NSAccessibilityElement])
        #expect(view.accessibilityRole() == .menu && view.accessibilityLabel() == "Things")
        #expect(all.map { $0.accessibilityRole() } == [.menuItem, .menuItem, .menuItem, .staticText], "the line between two groups is left out")
        #expect(all.map { $0.accessibilityLabel() } == ["Away", "Get Info, checked, Cmd + I", "More, submenu", "Heading"])
        #expect(all.map { $0.isAccessibilityEnabled() } == [false, true, true, true])
        #expect(!all[0].accessibilityPerformPress())
        #expect(all[2].accessibilityPerformPress() && m.levels.count == 2)
        keys("left home", m, s)
        #expect(m.focus as? NSAccessibilityElement === all[1] && s.window.window.accessibilityFocusedUIElement as? NSAccessibilityElement === all[1], "the entry under the keys has the focus")
        #expect(all[1].accessibilityPerformPress() && notes.all == ["info"] && !m.isOpen)
    }
}

/// An event made for the whole screen knows no place, so the place is told by it itself.
private final class ScrolledEvent: NSEvent {
    private var place = NSPoint.zero, made: NSEvent!
    static func at(_ place: NSPoint, _ event: NSEvent) -> NSEvent {
        let e = ScrolledEvent()
        (e.place, e.made) = (place, event)
        return e
    }
    override var type: NSEvent.EventType { .scrollWheel }
    override var window: NSWindow? { nil }
    override var locationInWindow: NSPoint { place }
    override var scrollingDeltaY: CGFloat { made.scrollingDeltaY }
    override var scrollingDeltaX: CGFloat { 0 }
    override var hasPreciseScrollingDeltas: Bool { true }
    override var momentumPhase: NSEvent.Phase { made.momentumPhase }
}
