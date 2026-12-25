import AppKit
import BrowserCore
import TestFolders
import Testing
@testable import Browser

/// Mistakes that a review found. Each of these failed before it was mended.
@Suite(.serialized) @MainActor struct FoundInReviewTests {
    private let config = ".config/\(Product.command)/config.toml"

    @Test func aFolderThatIsNotThereAtTheStartSaysSo() async {
        let s = await Stage(.ordinary(), at: "nowhere")
        #expect(s.pane.state == .failed(.missing) && s.window.message.content?.button == "Try Again")
        #expect(!s.status.contains("item"), "how many are in it is not known")
        s.home.file("nowhere/now.txt")
        await s.press("R")
        #expect(s.rows == ["now.txt"])
    }
    @Test func autoFollowsMacOSWhileRunning() async {
        let home = TestFolder.ordinary()
        NSApplication.shared.appearance = NSAppearance(named: .aqua)
        defer { NSApplication.shared.appearance = nil }
        let app = App(Surroundings(["HOME": home.path]), Outside())
        app.openWindow([home.path])
        #expect(!app.look.palette.isDark)
        NSApplication.shared.appearance = NSAppearance(named: .darkAqua)
        for _ in 0..<100 where !app.look.palette.isDark { try? await Task.sleep(for: .milliseconds(10)) }
        #expect(app.look.palette.isDark && app.windows[0].list.look.palette.isDark)
    }
    /// The menu has the same keys, so the window may not hand these on.
    @Test(arguments: ["cmd+up", "cmd+down", "cmd+o"]) func whileTypingTheseKeysDoNotReachTheMenu(key: String) async {
        let s = await Stage(.ordinary(), at: "Documents")
        await s.press("/ plan")
        let event = Press.event(KeyChord(key)!, in: s.window.window)!
        #expect(s.window.window.performKeyEquivalent(with: event))
        #expect(s.folder == "/Documents" && s.outside.notes.isEmpty && s.window.top.typed == "plan")
    }
    @Test func openWithHasTheSameLimitAsOpen() async {
        let home = TestFolder()
        for i in 0..<31 { home.file("\(i).txt") }
        let s = await Stage(home)
        await s.press("cmd+a")
        s.window.openChosen(with: URL(fileURLWithPath: "/x.app"))
        #expect(s.outside.notes.isEmpty && s.status.contains("The limit is 30"))
    }
    @Test func aTabInColumnsLeavesTheSelectionOfAnotherAlone() async {
        let home = TestFolder.ordinary()
        for i in 1...4 { home.file("Work/a\(i)") }
        home.file("Work/sub/x")
        let s = await Stage(home, config: "[list]\nview = \"columns\"", at: "Work")
        await s.press("j s s s")
        #expect(s.selected == ["a1", "a2", "a3"] && s.cursor == "a4")
        s.window.openTab(home.path + "/Work/sub", inFront: true); await s.settle()
        await s.press("h l")
        s.window.selectTab(0); await s.settle()
        #expect(s.selected == ["a1", "a2", "a3"] && s.cursor == "a4")
    }
    @Test func aColumnThatWasBeingReadComesBack() async {
        let home = TestFolder.ordinary()
        home.file("x/y/z/file")
        let s = await Stage(home, config: "[list]\nview = \"columns\"")
        s.window.openTab(home.path + "/x/y/z", inFront: false); await s.settle()
        s.window.selectTab(1); s.window.selectTab(0); await s.settle()
        s.window.selectTab(1); await s.settle()
        #expect(s.window.columns.shownFolders.map { String($0.dropFirst(home.path.count)) } == ["", "/x", "/x/y", "/x/y/z"])
    }
    @Test func aSearchEndsWithItsTab() async {
        let s = await Stage(.ordinary())
        await s.press("t")
        let pane = s.pane
        pane.find(.search, "plan")
        #expect(pane.isSearching)
        s.window.closeTab(s.window.front)
        #expect(!pane.isSearching)
        let last = s.pane
        last.find(.search, "plan")
        s.window.windowWillClose(Notification(name: NSWindow.willCloseNotification))
        #expect(!last.isSearching)
        await s.settle()
    }
    @Test func findsAreLookedForAgain() async {
        let s = await Stage(.ordinary())
        s.haveBeen(in: "Documents")
        await s.press("F txt return j")
        #expect(s.rows == ["plan.txt", "b.txt"] && s.cursor == "b.txt")
        s.home.remove("Documents/plan.txt")
        await s.press("R")
        #expect(s.rows == ["b.txt"] && s.cursor == "b.txt" && s.pane.found != nil)
    }
    @Test func findsInColumnsAreNotTakenForTheFolder() async {
        let s = await Stage(.ordinary(), config: "[list]\nview = \"columns\"", at: "Documents")
        await s.press("F notes return")
        #expect(s.rows == ["Notes"])
        await s.press("return")
        #expect(s.folder == "/Documents/Notes")
        let above = s.window.columns.rows(of: s.home.path + "/Documents")!.model
        #expect((0..<above.count).map(above.name) == ["Notes", "plan.txt"])
    }
    @Test func copyingFiles() async {
        let s = await Stage(.ordinary(), at: "Downloads")
        await s.press("cmd+a cmd+c")
        #expect(s.outside.notes == ["copy files \(["one.jpg", "three.jpg", "two.zip"].map { s.home.path + "/Downloads/" + $0 }.joined(separator: " "))"])
    }
    /// macOS asks the user about Desktop and some others. That may only happen when the user goes there.
    @Test func aFolderMacOSAsksAboutIsNotReadBeforeOneGoesThere() async {
        let home = TestFolder.ordinary()
        home.file("Desktop/note.txt")
        let s = await Stage(home)
        func inside() -> Bool { s.window.preview.preview?.facts.contains { $0.0 == "Contains" } == true }
        #expect(s.cursor == "Desktop" && s.window.preview.preview?.name == "Desktop" && !inside())
        await s.press("z c")
        #expect(s.window.columns.shownFolders == [home.path])
        await s.press("l h")
        #expect(s.window.columns.shownFolders == [home.path, home.path + "/Desktop"] && inside())
        s.app.applicationWillTerminate(Notification(name: NSApplication.willTerminateNotification))
        #expect(App(Surroundings(["HOME": home.path]), Outside()).mayLook(into: home.path + "/Desktop"), "and it is remembered")
    }
    @Test func lettersOnAGreekOrRussianKeyboard() {
        // The keyboard in use counts for made-up events, too, so this looks at the table itself.
        #expect(KeyChord.american(38)! == ("j", "J") && KeyChord.american(17)! == ("t", "T") && KeyChord.american(44)! == ("/", "?") && KeyChord.american(46)! == ("m", "M"))
        #expect(KeyChord.american(10) == nil && KeyChord.american(36) == nil && KeyChord.american(300) == nil)
        func event(_ typed: String, _ code: UInt16, _ flags: NSEvent.ModifierFlags = []) -> NSEvent {
            NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0, context: nil, characters: typed, charactersIgnoringModifiers: typed, isARepeat: false, keyCode: code)!
        }
        #expect(KeyChord.possible(event("о", 38)).contains(KeyChord("j")!))
        #expect(KeyChord.possible(event("е", 17, .command)).contains(KeyChord("cmd+t")!))
        #expect(KeyChord.possible(event("П", 5, .shift)).contains(KeyChord("G")!))
    }
    @Test func aChangedPreviewSettingShowsAtOnce() async {
        let s = await Stage(.ordinary(), config: "[preview]\ntext = true", at: "Documents/Notes")
        #expect(s.window.preview.preview?.text != nil)
        s.home.file(config, "[preview]\ntext = false")
        s.app.filesChanged(); await s.settle()
        #expect(s.window.preview.preview?.text == nil && s.window.preview.preview != nil)
    }
    @Test func shortcutsWorkWhileTheKeysAreShown() async {
        let s = await Stage(.ordinary())
        await s.press("? cmd+t")
        #expect(s.window.keysView == nil && s.window.panes.count == 2)
        await s.press("? cmd+q")
        #expect(s.outside.notes == ["quit"])
    }
    @Test func anOrderChosenWhileAFolderIsReadCounts() async {
        let s = await Stage(.ordinary())
        s.window.go(s.home.path + "/Downloads")
        s.window.run(.sort_size)
        await s.settle()
        #expect(s.folder == "/Downloads" && s.rows == ["three.jpg", "two.zip", "one.jpg"])
    }
    @Test func pinsThatCannotBeReadAreNotReplaced() async {
        let s = await Stage(.ordinary(), at: "Documents")
        let pins = ".config/\(Product.command)/pins.txt"
        s.home.file(pins, "~/Downloads\n"); s.home.mode(pins, 0)
        #expect(!s.app.togglePin(s.home.path + "/Empty"))
        s.home.mode(pins, 0o644)
        #expect(s.home.text(pins) == "~/Downloads\n")
    }
    @Test func aMistakeAtTheStartDoesNotForgetWhatWasChosen() async {
        let home = TestFolder.ordinary(), end = Notification(name: NSApplication.willTerminateNotification)
        func start() -> App { App(Surroundings(["HOME": home.path]), Outside()) }
        home.file(config, "[preview]\nwidth = 300")
        let first = start()
        first.change { $0.previewWidth = 333 }
        first.applicationWillTerminate(end)
        home.file(config, "[preview]\nwidth = ")
        let second = start()
        #expect(second.warning != nil)
        second.applicationWillTerminate(end)
        home.file(config, "[preview]\nwidth = 300")
        #expect(start().settings.previewWidth == 333)
    }
}
