import AppKit
@testable import BrowserCore
import TestFolders
import Testing
@testable import Browser

/// What the second review of the first version found.
@Suite(.serialized) @MainActor struct SecondReviewTests {
    private func mouse(_ view: NSView, _ type: NSEvent.EventType, _ at: CGPoint, _ clicks: Int = 1) -> NSEvent {
        NSEvent.mouseEvent(with: type, location: view.convert(at, to: nil), modifierFlags: [], timestamp: 0, windowNumber: view.window!.windowNumber, context: nil, eventNumber: 0, clickCount: clicks, pressure: 1)!
    }

    /// The offered rest of a path must not be taken for something typed, or it would be followed down to the last folder.
    @Test func anOfferedPathIsOneStepOnly() async {
        let home = TestFolder()
        home.file("Alpha/Beta/Gamma/leaf.txt")
        let s = await Stage(home)
        await s.press(":")
        let editor = s.window.top.subviews.compactMap { ($0 as? NSTextField)?.currentEditor() as? NSTextView }.first!
        editor.insertText("~/", replacementRange: editor.selectedRange); await s.settle()
        #expect(await s.until { editor.string == "~/Alpha/" })
        try? await Task.sleep(for: .milliseconds(200))
        #expect(editor.string == "~/Alpha/" && editor.selectedRange == NSRange(location: 2, length: 6))
        editor.insertText("A", replacementRange: editor.selectedRange)
        #expect(await s.until { editor.string == "~/Alpha/" && editor.selectedRange.location == 3 })
    }
    @Test func pathsInPlacesOfTheUserAreOfferedAfterTheFirstVisit() async {
        let s = await Stage(.ordinary())
        await s.press(": ~ / D o c u m e n t s / p")
        try? await Task.sleep(for: .milliseconds(200))
        #expect(s.window.top.typed == "~/Documents/p")
        await s.press("escape")
        s.window.go(s.home.path + "/Documents"); await s.settle()
        await s.press(": ~ / D o c u m e n t s / p")
        #expect(await s.until { s.window.top.typed == "~/Documents/plan.txt" })
    }

    @Test func draggingInAnEmptyColumn() async {
        let s = await Stage(.ordinary(), config: "[list]\nview = \"columns\"", at: "Empty")
        let rows = s.window.columns.rows(of: s.home.path + "/Empty")!
        rows.mouseDown(with: mouse(rows, .leftMouseDown, CGPoint(x: 50, y: 80)))
        rows.mouseDragged(with: mouse(rows, .leftMouseDragged, CGPoint(x: 70, y: 2)))
        rows.mouseUp(with: mouse(rows, .leftMouseUp, CGPoint(x: 70, y: 2)))
        #expect(s.selected.isEmpty)
    }

    @Test func aLinkToAProgramIsAProgram() async {
        let home = TestFolder()
        home.folder("Apps/Tool.app/Contents"); home.link("Tool.app", to: "Apps/Tool.app"); home.link("Short", to: "Apps/Tool.app")
        let s = await Stage(home)
        for name in ["Tool.app", "Short"] {
            let entry = s.pane.shown.entry(s.pane.shown.row(named: name)!)
            #expect(!entry.opensAsFolder && entry.flags.contains(.package), "\(name)")
        }
    }
    @Test func aLinkHasTheSizeOfItsFile() async {
        let home = TestFolder()
        home.file("big", String(repeating: "x", count: 5000)); home.link("link", to: "big")
        let s = await Stage(home)
        #expect(s.pane.shown.entry(s.pane.shown.row(named: "link")!).size == 5000)
    }

    @Test(arguments: ["a | b", "ends ", "#one", "\"quoted\" \\ x", "two\nlines"]) func pinningAnyName(name: String) {
        var pins = Pins("# mine\n~/plain | Name\n")
        pins.toggle("/h/" + name, home: "/h")
        #expect(pins.places(home: "/h").map(\.path) == ["/h/plain", "/h/" + name] && pins.places(home: "/h")[1].title == name)
        #expect(Pins(pins.text).places(home: "/h").map(\.path) == ["/h/plain", "/h/" + name], "also after a restart")
        pins.toggle("/h/" + name, home: "/h")
        #expect(pins.text == "# mine\n~/plain | Name\n")
    }

    @Test func linksAndSearchesDoNotLeadIntoPlacesOfTheUser() async {
        let home = TestFolder.ordinary()
        home.link("link", to: "Documents")
        let s = await Stage(home, config: "[list]\nview = \"columns\"")
        s.pane.shown.setCursor(s.pane.shown.row(named: "link")); s.window.pane(s.pane, changed: .selection); await s.settle()
        #expect(!s.window.columns.shownFolders.contains { $0.hasSuffix("/link") })
        await s.press("F plan return")
        #expect(s.rows.isEmpty && s.status.contains("without Documents, Downloads"), "\(s.status)")
        await s.press("escape")
        s.window.go(home.path + "/Documents"); await s.settle()
        s.window.go(home.path); await s.settle()
        await s.press("F plan return")
        #expect(s.rows == ["plan.txt"])
    }

    @Test func aDoubleClickWithSingleClickOn() async {
        let home = TestFolder()
        home.file("inner/one.txt")
        let s = await Stage(home, config: "[general]\nsingle_click = true")
        let list = s.window.list, at = CGPoint(x: list.rect(0).midX, y: list.rect(0).midY)
        for n in 1...2 {
            list.mouseDown(with: mouse(list, .leftMouseDown, at, n)); list.mouseUp(with: mouse(list, .leftMouseUp, at, n))
            await s.settle()
        }
        #expect(s.folder == "/inner" && s.outside.notes.isEmpty)
    }

    @Test func openWithWithoutASelection() async {
        let s = await Stage(.ordinary(), at: "Downloads")
        await s.press("cmd+a")
        s.pane.shown.invert()
        #expect(s.pane.shown.selectedCount == 0 && s.window.openWithMenu().items.first?.title != "Nothing is selected")
    }

    @Test func everyCommandHasAKeyWhenLettersType() {
        let map = KeyMap(lettersType: true)
        for command in Command.allCases where !command.info.keys.isEmpty { #expect(!map.keys(for: command).isEmpty, "\(command.rawValue)") }
        for keys in Command.allCases.flatMap(map.keys) { #expect(!keys[0].isText) }
    }
    @Test func controlStandsInForALetterThatTypes() async {
        let s = await Stage(.ordinary(), config: "[general]\ntyping = \"filter\"", at: "Downloads")
        let keys = KeyMap(lettersType: true).keys(for: .sort_size)[0]
        #expect(keys[0].modifiers.contains(.control))
        await s.press("ctrl+" + keys[0].key + " " + keys[1].key)
        #expect(s.pane.shown.sort.key == .size && s.pane.finding == nil)
    }

    @Test func theTabInFrontAndTheButtonAreAlwaysThere() async {
        let s = await Stage(.ordinary(), size: NSSize(width: 700, height: 500))
        for _ in 1...31 { s.window.openTab(s.home.path + "/Downloads") }
        await s.settle()
        for i in [31, 0, 15] {
            s.window.selectTab(i)
            let tabs = s.window.tabs, front = tabs.zones[i].rect, plus = tabs.zones.last!.rect
            #expect(front.minX >= 0 && front.width >= 44 && front.maxX <= plus.minX && plus.maxX <= tabs.bounds.width, "tab \(i): \(front) \(plus)")
        }
    }

    @Test func aByteOrderMarkIsNoMistake() throws { #expect(try Settings.parse("\u{FEFF}[general]\nsingle_click = true").singleClick) }

    @Test func narrowNamesAreDrawn() async {
        let s = await Stage()
        let image = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 40, pixelsHigh: 40, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: image)
        let p = Painter(s.app.look)!, wide = s.app.look.lines.line("l", .init(font: .normal, role: .text)).width
        #expect(p.text("l", .normal, .text, x: 5, middle: 20, width: wide) > 0)
        NSGraphicsContext.restoreGraphicsState()
    }
    @Test func programsInColumnsHaveTheirIcon() async {
        let s = await Stage(.ordinary(), config: "[list]\nview = \"columns\"")
        #expect(s.window.columns.rows(of: s.home.path)?.iconFromMac != nil)
    }
}
