import AppKit
import Testing
import TestFolders
@testable import Browser
@testable import BrowserCore

extension Stage {
    var settings: SettingsController { app.settingsWindow! }
    var config: String? { home.text(".config/\(Product.command)/config.toml") }
    /// Opens the settings, on a page.
    func openSettings(_ page: String = "look", size: NSSize = NSSize(width: 880, height: 660)) {
        window.run(.open_settings)
        settings.window.setContentSize(size)
        settings.open(settings.pages.firstIndex { $0.id == page }!)
    }
    func pressSettings(_ keys: String) {
        for key in keys.split(separator: " ") {
            let event = Press.event(KeyChord(String(key))!, in: settings.window)!
            if !settings.window.performKeyEquivalent(with: event) { settings.window.sendEvent(event) }
        }
    }
    /// Presses the part of a line whose spoken name ends so.
    func pressPart(_ line: String, _ name: String) {
        guard let i = settings.list.parts(of: line).firstIndex(where: { $0.part.name.hasSuffix(name) }) else { Issue.record("\(line) has no \(name)"); return }
        settings.list.press(line, i)
    }
    func pictureOfSettings(_ name: String) {
        guard let folder = ProcessInfo.processInfo.environment["BROWSER_TEST_PICTURES"] else { return }
        try? Snapshot.picture(of: settings.window)?.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: folder + "/" + name + ".png"))
    }
}

@Suite(.serialized) @MainActor struct SettingsWindowTests {
    private let mine = "# mine\n[look]  # look\nfont_size = 14 # my eyes\n\n[list]\nrow_height = 40\n"

    @Test func aChangeIsWrittenAndShownAtOnce() async {
        let s = await Stage(.ordinary(), config: mine, vim: false)
        s.openSettings("files")
        s.pressPart("list.show_hidden", "off")
        #expect(s.config == mine + "show_hidden = true\n")
        #expect(s.app.settings.showHidden && s.pane.model.showHidden)
        s.pressPart("list.view", "Columns")
        #expect(s.config == mine + "show_hidden = true\nview = \"columns\"\n" && s.pane.view == .columns)
    }
    @Test func withoutAFileOneIsMadeWithEverySettingInIt() async {
        let s = await Stage(.ordinary(), vim: false)
        #expect(s.config == nil)
        s.openSettings("look")
        #expect(s.config == nil, "looking at the settings writes nothing")
        s.pressPart("look.tabs_always", "on")
        #expect(s.config?.contains("# tabs_always = true") == true && s.config?.contains("\ntabs_always = false\n") == true)
        s.settings.undo()
        #expect(s.config == Guides.startingFile())
    }
    @Test func undoPutsBackWhatStoodThere() async {
        let s = await Stage(.ordinary(), config: mine, vim: false)
        s.openSettings("look")
        s.settings.list.parts(of: "look.font_size")[0].part.step!(1)
        #expect(s.config == mine.replacingOccurrences(of: "= 14", with: "= 15"))
        s.pressPart("look.font_size", "reset to default")
        #expect(s.config?.contains("# font_size = 15 # my eyes") == true && s.app.settings.fontSize == 13)
        s.pressSettings("cmd+z cmd+z")
        #expect(s.app.settings.fontSize == 14 && s.config?.contains("# my eyes") == true)
        #expect(s.settings.side.zones.first { $0.name == "Undo" }?.isEnabled == false)
    }
    @Test func aMistakeInTheFileIsSaidAndNothingIsWritten() async {
        let s = await Stage(.ordinary(), config: mine, vim: false)
        s.openSettings("files")
        let wrong = mine + "row_hight = 3\n"
        s.home.file(".config/\(Product.command)/config.toml", wrong)
        s.pressPart("list.show_hidden", "off")
        #expect(s.config == wrong && !s.app.settings.showHidden && s.app.settings.rowHeight == 40, "the last good settings stay")
        #expect(s.settings.list.cards[0].lines[0].help.contains("line 7") && s.settings.list.cards[0].lines[0].isWarning)
        s.pressPart("trouble", "Settings File")
        #expect(s.outside.notes.last?.hasPrefix("open ") == true)
        // Mended in the editor.
        s.home.file(".config/\(Product.command)/config.toml", mine)
        s.app.filesChanged()
        #expect(s.settings.list.rect(of: "trouble") == nil)
    }
    @Test func aFileThatIsNoTextIsLeftAlone() async throws {
        let s = await Stage(.ordinary(), config: mine, vim: false)
        s.openSettings("files")
        let bytes = Data("[list]\n# caf".utf8) + Data([0xE9]) + Data("\n".utf8), url = URL(fileURLWithPath: s.home.path + "/.config/\(Product.command)/config.toml")
        try bytes.write(to: url)
        s.pressPart("list.show_hidden", "off")
        #expect(try Data(contentsOf: url) == bytes)
        #expect(s.settings.list.cards[0].lines[0].help.contains("can't be read"))
    }
    @Test func whatIsSetHereWinsOverWhatWasDragged() async {
        let s = await Stage(.ordinary(), config: mine, vim: false)
        s.app.change { $0.sidebarWidth = 260; $0.previewWidth = 333 }
        s.openSettings("sides")
        #expect(s.settings.list.rect(of: "sidebar.width") != nil, "it was changed, so it is not hidden")
        s.pressPart("sidebar.width", "reset to default")
        #expect(s.app.settings.sidebarWidth == 200 && s.app.settings.previewWidth == 333)
        s.app.filesChanged()
        #expect(s.app.settings.sidebarWidth == 200 && s.app.settings.previewWidth == 333)
    }
    @Test func sortingByHandStaysWhenAnotherSettingChanges() async {
        let s = await Stage(.ordinary(), config: mine, vim: false)
        s.window.run(.sort_size)
        s.openSettings("files")
        s.pressPart("list.folders_first", "on")
        #expect(s.app.settings.sort == Sort(key: .size, reversed: true, foldersFirst: false))
    }
    @Test func aSliderShowsAtOnceAndWritesOnceItIsLetGo() async {
        let s = await Stage(.ordinary(), config: mine, vim: false)
        s.openSettings("files")
        let slide = s.settings.list.parts(of: "list.row_height")[0].part.drag!
        slide(0, false)
        #expect(s.app.settings.rowHeight == 18 && s.window.list.rowHeight == 19 && s.config == mine)
        slide(1, true)
        #expect(s.app.settings.rowHeight == 80 && s.config == mine.replacingOccurrences(of: "40", with: "80"))
        s.settings.undo()
        #expect(s.config == mine && s.app.settings.rowHeight == 40)
    }
    @Test func aNumberIsTypedAndChecked() async {
        let s = await Stage(.ordinary(), config: mine, vim: false)
        s.openSettings("files")
        s.settings.list.press("list.row_height", 1)
        let field = s.settings.list.subviews.compactMap { $0 as? NSTextField }.first!
        field.stringValue = "500"
        #expect(!s.settings.list.finishEditing() && s.config == mine && s.settings.list.isEditing)
        field.stringValue = "44"
        #expect(s.settings.list.finishEditing() && !s.settings.list.isEditing && s.app.settings.rowHeight == 44)
    }
    @Test func placesAndColumnsAreSwitchedOneByOne() async {
        let s = await Stage(.ordinary(), config: mine, vim: false)
        s.openSettings("sides")
        s.pressPart("sidebar.places", "Music, off")
        s.pressPart("sidebar.places", "Desktop, on")
        #expect(s.app.settings.places == ["home", "documents", "downloads", "pictures", "trash", "music"])
        s.settings.open(2)
        s.pressPart("list.columns", "Kind, on")
        #expect(s.app.settings.columns == [.size, .changed] && s.config?.contains("columns = [\"size\", \"changed\"]") == true)
        #expect(s.settings.list.cards.flatMap(\.lines).first { $0.id == "list.kind_width" } == nil)
        s.settings.search("width kind")
        #expect(s.settings.list.cards.flatMap(\.lines).first { $0.id == "list.kind_width" }?.isDim == true)
    }
    /// Whoever remembers what a setting was called before finds it by that name, too.
    @Test func whatItWasCalledBeforeStillFindsIt() async {
        let s = await Stage(.ordinary(), config: "", vim: false)
        s.openSettings()
        for page in s.settings.pages { for group in page.groups { for item in group.items {
            for old in [item.former, group.former, page.former] where !old.isEmpty {
                s.settings.search(old)
                #expect(s.settings.list.rect(of: item.row.key) != nil, "\(old)")
            }
        } } }
    }
    @Test func rareSettingsWaitUnlessTheyWereChanged() async {
        let s = await Stage(.ordinary(), config: mine + "long_names = \"end\"\n", vim: false)
        s.openSettings("files")
        #expect(s.settings.list.rect(of: "list.long_names") != nil && s.settings.list.rect(of: "list.hidden_last") == nil)
        s.settings.list.press("files/View & Sorting", 0)
        #expect(s.settings.list.rect(of: "list.hidden_last") != nil)
        // It does not vanish under the pointer when it goes back to its usual value.
        s.pressPart("list.long_names", "reset to default")
        #expect(s.settings.list.rect(of: "list.long_names") != nil && s.app.settings.longNames == .middle)
    }
    @Test func theSearchFindsEverySetting() async {
        let s = await Stage(.ordinary(), config: mine, vim: false)
        s.openSettings()
        for item in s.settings.pages.flatMap({ $0.groups.flatMap(\.items) }) {
            s.settings.search(item.title)
            #expect(s.settings.list.rect(of: item.row.key) != nil, "\(item.title)")
        }
        s.settings.search("height row")
        #expect(s.settings.list.cards.count == 2)
        s.settings.list.zones.last?.action()
        #expect(s.settings.query.isEmpty && s.settings.pages[s.settings.page].id == "files" && s.settings.list.rect(of: "columns.row_height") != nil)
        s.settings.search("xyzzy")
        #expect(s.settings.list.cards.flatMap(\.lines).map(\.id) == ["nothing"])
        s.pressSettings("escape")
        #expect(s.settings.query.isEmpty)
    }
    @Test func aLongExplanationIsNotSqueezedIntoAColumn() async {
        let s = await Stage(.ordinary(), config: mine, vim: false)
        for (width, isBeside) in [(480.0, false), (900, true)] {
            s.openSettings("behaviour", size: NSSize(width: width, height: 620))
            let list = s.settings.list, box = list.rect(of: "general.return_key")!, first = list.parts(of: "general.return_key")[0].rect
            #expect((first.minX > box.minX + 60) == isBeside, "\(width)")
        }
    }
    @Test func theKeyboardReachesEverything() async {
        let s = await Stage(.ordinary(), config: mine, vim: false)
        s.openSettings("files")
        s.pressSettings("down down down down down space")
        #expect(s.settings.list.focus?.line == "list.show_hidden" && s.app.settings.showHidden)
        s.pressSettings("left")
        #expect(!s.app.settings.showHidden)
        s.pressSettings("home right")
        #expect(s.app.settings.view == .columns)
        s.pressSettings("backspace")
        #expect(s.app.settings.view == .list)
        s.pressSettings("cmd+1")
        #expect(s.settings.pages[s.settings.page].id == "look")
        // Every line can be reached with the arrow.
        for page in s.settings.pages.indices {
            s.settings.open(page)
            var seen: Set<String> = []
            while s.settings.list.move(line: 1) { seen.insert(s.settings.list.focus!.line) }
            #expect(seen == Set(s.settings.list.cards.flatMap(\.lines).filter { !$0.parts.isEmpty }.map(\.id)))
        }
        s.pressSettings("escape escape")
        #expect(s.app.settingsWindow == nil)
    }
    @Test func noKeyReachesTheFilesBehind() async {
        let s = await Stage.changing(at: "Downloads", vim: false)
        s.openSettings()
        for key in ["cmd+backspace", "cmd+d", "cmd+a", "cmd+x", "cmd+v", "cmd+shift+n", "cmd+t", "cmd+alt+backspace", "return", "down"] { s.pressSettings(key) }
        await s.settle()
        #expect(s.window.panes.count == 1)
        #expect(s.selected == ["one.jpg"])
        #expect(s.question == nil && s.outside.clipboard.isEmpty)
        #expect(s.has("Downloads/one.jpg"))
        s.pressSettings("cmd+w")
        #expect(s.app.settingsWindow == nil && s.app.windows.count == 1 && s.window.panes.count == 1)
    }
    @Test func nothingStaysWhenItIsClosed() async {
        let s = await Stage(.ordinary(), config: mine, vim: false)
        weak var controller: SettingsController?
        weak var list: SettingsList?
        weak var window: NSWindow?
        autoreleasepool {
            s.openSettings("files")
            s.pressSettings("down space")
            (controller, list, window) = (s.settings, s.settings.list, s.settings.window)
            s.settings.window.close()
        }
        #expect(await s.until { controller == nil })
        #expect(await s.until { list == nil })
        #expect(await s.until { window == nil })
    }
    @Test func itFollowsTheFileAndTheLastWindow() async {
        let s = await Stage(.ordinary(), config: mine, vim: false)
        s.openSettings("files")
        s.home.file(".config/\(Product.command)/config.toml", mine.replacingOccurrences(of: "40", with: "50"))
        s.app.filesChanged()
        #expect(s.settings.list.parts(of: "list.row_height")[1].part.name.hasSuffix("50"))
        s.window.window.close()
        #expect(s.app.settingsWindow == nil)
    }

    @Test func pictures() async {
        for dark in [true, false] {
            let s = await Stage(.ordinary(), config: "[look]\nfont_size = 14\n[preview]\nshow = false\n", dark: dark, vim: false), side = dark ? "dark" : "light"
            s.openSettings()
            for page in s.settings.pages {
                s.openSettings(page.id)
                s.pictureOfSettings("settings-\(page.id)-\(side)")
                s.openSettings(page.id, size: NSSize(width: 480, height: 620))
                s.pictureOfSettings("settings-\(page.id)-narrow-\(side)")
                for line in s.settings.list.cards.flatMap(\.lines) {
                    let parts = s.settings.list.parts(of: line.id), box = s.settings.list.rect(of: line.id)!
                    for (i, one) in parts.enumerated() {
                        #expect(box.insetBy(dx: 0, dy: -1).contains(one.rect), "\(line.id) \(one.part.name)")
                        for other in parts[(i + 1)...] { #expect(!one.rect.insetBy(dx: 1, dy: 1).intersects(other.rect), "\(one.part.name) and \(other.part.name)") }
                    }
                }
            }
            s.openSettings()
            s.settings.search("width")
            s.pressSettings("down down")
            s.pictureOfSettings("settings-search-\(side)")
        }
    }
}

@Suite(.serialized) @MainActor struct SettingsFieldTests {
    @Test func aRefusedFieldStaysTheOnlyOneThatIsOpen() async {
        let s = await Stage(.ordinary(), vim: false)
        s.openSettings("look")
        func pressNumber() { s.settings.list.press("look.font_size", s.settings.list.parts(of: "look.font_size").firstIndex { if case .field = $0.part.kind { true } else { false } } ?? -1) }
        pressNumber()
        let fields = { s.settings.list.subviews.compactMap { $0 as? NSTextField }.filter(\.isEditable) }
        fields().first?.stringValue = "abc"
        pressNumber()
        #expect(fields().count == 1)
    }
}
