import AppKit
import Testing
import TestFolders
@testable import Browser
@testable import BrowserCore

@Suite(.serialized) @MainActor struct SettingsKeysTests {
    private func keys(_ s: Stage, _ command: Command) -> [String] { s.app.keyMap.keys(for: command).map(\.written) }
    private func line(_ s: Stage, _ command: Command) -> SettingsList.Line? { s.settings.list.cards.flatMap(\.lines).first { $0.id == "keys.\(command.rawValue)" } }

    @Test func everyCommandIsThereWithItsKeys() async {
        let s = await Stage(.ordinary(), vim: false)
        s.openSettings("keyboard")
        for command in Command.all {
            let shown = line(s, command)?.parts.compactMap { if case .keys(let text, _) = $0.kind { return text }; return nil }
            #expect(shown == s.app.keyMap.keys(for: command).map(\.spelled), "\(command)")
        }
    }
    @Test func aKeyIsChangedByPressingIt() async {
        let s = await Stage(.ordinary(), config: "# mine\n", vim: false)
        s.openSettings("keyboard")
        s.pressPart("keys.new_tab", "Cmd T")
        #expect(s.settings.recording?.command == .new_tab)
        s.pressSettings("cmd+j")
        #expect(s.settings.recording == nil && keys(s, .new_tab) == ["cmd+j"] && s.config == "# mine\n\n[keys]\nnew_tab = [\"cmd+j\"]\n")
        // It works in the window at once, and the old one no longer.
        await s.press("cmd+j")
        #expect(s.window.panes.count == 2)
        await s.press("cmd+t")
        #expect(s.window.panes.count == 2)
        s.pressPart("keys.new_tab", "add shortcut")
        s.pressSettings("ctrl+shift+j")
        #expect(keys(s, .new_tab) == ["cmd+j", "ctrl+shift+j"])
        s.pressPart("keys.new_tab", "reset to default")
        #expect(keys(s, .new_tab) == ["cmd+t"] && s.config?.contains("new_tab") == false)
        s.settings.undo()
        #expect(keys(s, .new_tab) == ["cmd+j", "ctrl+shift+j"])
    }
    @Test func aKeyIsTakenAway() async {
        let s = await Stage(.ordinary(), config: "", vim: false)
        s.openSettings("keyboard")
        s.pressPart("keys.edit_path", "Cmd L")
        s.pressPart("keys.edit_path", "Remove shortcut")
        #expect(keys(s, .edit_path) == ["cmd+shift+g"])
        s.settings.list.focus(on: "keys.edit_path")
        s.pressSettings("backspace")
        #expect(keys(s, .edit_path) == [] && s.config?.contains("edit_path = []") == true)
        s.pressPart("keys", "Defaults")
        #expect(s.app.settings.keys.isEmpty && keys(s, .edit_path) == ["cmd+l", "cmd+shift+g"])
    }
    @Test func aClashNamesTheOtherCommand() async {
        let s = await Stage(.ordinary(), config: "", vim: false)
        s.openSettings("keyboard")
        s.pressPart("keys.go_home", "add shortcut")
        s.pressSettings("cmd+t")
        #expect(line(s, .go_home)?.help == "Cmd + T is already used by “New Tab”." && s.app.settings.keys.isEmpty)
        s.pressPart("keys.go_home", "Cancel")
        #expect(s.app.settings.keys.isEmpty && s.settings.recording == nil)
        s.pressPart("keys.go_home", "add shortcut")
        s.pressSettings("cmd+t")
        s.pressPart("keys.go_home", "Use for Home")
        #expect(keys(s, .go_home) == ["cmd+shift+h", "cmd+t"] && keys(s, .new_tab) == [])
        // From one that has it in the file it is taken there, too; or else the file would have a mistake.
        s.pressPart("keys.go_root", "add shortcut")
        s.pressSettings("cmd+t")
        s.pressPart("keys.go_root", "Use for Startup Disk")
        #expect(keys(s, .go_root) == ["cmd+shift+c", "cmd+t"] && keys(s, .go_home) == ["cmd+shift+h"] && !s.app.isConfigWrong)
        #expect(s.app.settings.keys[.go_home] == nil, "it has its usual keys again")
    }
    @Test func keysOfOthersAreRefused() async {
        let s = await Stage(.ordinary(), config: "", vim: false)
        s.openSettings("keyboard")
        s.pressPart("keys.refresh", "add shortcut")
        for (key, why) in [("alt+j", "window managers"), ("cmd+shift+4", "macOS"), ("j", "types a name")] {
            s.pressSettings(key)
            #expect(line(s, .refresh)?.help.contains(why) == true && line(s, .refresh)?.isWarning == true, "\(key)")
        }
        #expect(s.settings.recording != nil && s.app.settings.keys.isEmpty)
        s.pressSettings("escape")
        #expect(s.settings.recording == nil && s.app.settingsWindow != nil)
    }
    @Test func withVimTwoLettersAreOneKey() async {
        let s = await Stage(.ordinary())
        s.openSettings("keyboard")
        s.pressPart("keys.go_root", "add shortcut")
        s.pressSettings("g q")
        #expect(keys(s, .go_root).last == "g q")
        s.pressPart("keys.go_root", "add shortcut")
        s.pressSettings("W")
        #expect(s.settings.recording != nil)
        #expect(await s.until { s.settings.recording == nil } && keys(s, .go_root).last == "W")
        // "g" alone would take all that begin with it.
        s.pressPart("keys.refresh", "add shortcut")
        s.pressSettings("g")
        #expect(await s.until { line(s, .refresh)?.help.contains(" more.") == true })
    }
    @Test func commandsAreFoundByNameAndByKey() async {
        let s = await Stage(.ordinary(), vim: false)
        s.openSettings("keyboard")
        for (text, command) in [("rename", Command.rename), ("shortcuts", .show_keys), ("⌘T", .new_tab), ("cmd+t", .new_tab), ("Cmd + T", .new_tab), ("the whole disk", .go_root), ("going places", .refresh), ("bin", .trash)] {
            s.settings.search(text)
            #expect(line(s, command) != nil, "\(text)")
        }
        s.settings.list.zones.last { $0.name.hasPrefix("Keyboard") }?.action()
        #expect(s.settings.query.isEmpty && line(s, .new_tab) != nil)
    }
    /// The pointer over the middle of a part.
    private func point(_ s: Stage, at place: CGPoint) {
        let list = s.settings.list
        list.mouseMoved(with: NSEvent.mouseEvent(with: .mouseMoved, location: list.convert(place, to: nil), modifierFlags: [], timestamp: 0, windowNumber: s.settings.window.windowNumber, context: nil, eventNumber: 0, clickCount: 0, pressure: 0)!)
    }
    private func kinds(_ s: Stage, _ command: Command) -> [SettingsList.Part.Kind] { line(s, command)?.parts.map(\.kind) ?? [] }

    @Test func oneMayBeAddedWhereThePointerIsAndNothingMoves() async {
        let s = await Stage(.ordinary(), vim: false)
        s.openSettings("keyboard")
        let list = s.settings.list, id = "keys.open", before = list.parts(of: id).map(\.rect)
        #expect(list.pointed == nil && !list.showsAdding(id))
        point(s, at: CGPoint(x: list.rect(of: id)!.minX + 30, y: list.rect(of: id)!.midY))
        #expect(list.showsAdding(id) && !list.showsAdding("keys.unfold"))
        #expect(list.parts(of: id).map(\.rect) == before)
        // It stands before the keys, and says in words what it does.
        #expect(kinds(s, .open).first == .add("Add Shortcut") && before[0].maxX < before[1].minX)
        list.press(id, 0)
        #expect(s.settings.recording?.command == .open && s.settings.recording?.replaces == nil)
    }
    @Test func theKeyboardAndScreenReadersReachIt() async {
        let s = await Stage(.ordinary(), vim: false)
        s.openSettings("keyboard")
        let list = s.settings.list
        list.focus(on: "keys.new_tab")
        #expect(list.focus?.part == 1 && list.showsAdding("keys.new_tab"), "one begins at the key it has")
        s.pressSettings("left return")
        #expect(s.settings.recording?.command == .new_tab && s.settings.recording?.replaces == nil)
        s.pressSettings("escape")
        #expect(list.zones.contains { $0.name == "New Tab, add shortcut" })
    }
    @Test func aCommandWithoutAShortcutSaysNone() async {
        let s = await Stage(.ordinary(), vim: false)
        s.openSettings("keyboard")
        #expect(kinds(s, .copy_name) == [.add("Add Shortcut"), .none] && !kinds(s, .open).contains(.none))
        s.settings.list.press("keys.copy_name", 1)
        #expect(s.settings.recording?.command == .copy_name)
    }
    @Test func eachPartSaysWhatItDoes() async {
        let s = await Stage(.ordinary(), config: "[keys]\ngo_desktop = [\"cmd+j\"]\n", vim: false)
        s.openSettings("keyboard")
        let top = s.settings.list.cards.flatMap(\.lines).first { $0.id == "keys" }
        #expect(top?.title == "1 custom shortcut" && top?.help == "Click a shortcut to change it. Point at a row to add another.")
        #expect(top?.parts.map(\.kind) == [.button("Reset All to Defaults")])
        #expect(line(s, .go_desktop)?.parts[1].tip == "Click to change" && line(s, .go_desktop)?.reset?.tip == "Reset to Default")
        s.pressPart("keys", "Defaults")
        #expect(s.settings.list.cards.flatMap(\.lines).first { $0.id == "keys" }?.title == "", "the explanation stays")
    }
    /// In a narrow window with large letters every part stays inside and beside the others.
    @Test func itFitsInANarrowWindow() async {
        let s = await Stage(.ordinary(), config: "[look]\nfont_size = 20\n[keys]\nopen = [\"return\", \"cmd+down\", \"cmd+o\", \"ctrl+alt+shift+cmd+forwarddelete\"]\n", vim: false)
        s.openSettings("keyboard", size: NSSize(width: 480, height: 620))
        for command in Command.all {
            let id = "keys." + command.rawValue, box = s.settings.list.rect(of: id)!, parts = s.settings.list.parts(of: id).map(\.rect)
            for (i, one) in parts.enumerated() {
                #expect(box.contains(one), "\(command)")
                for other in parts[..<i] { #expect(!one.intersects(other), "\(command)") }
            }
        }
    }
    @Test func pictures() async {
        for dark in [true, false] {
            let s = await Stage(.ordinary(), config: "[keys]\ngo_desktop = [\"cmd+j\"]\n", dark: dark, vim: !dark), side = dark ? "dark" : "light"
            s.openSettings("keyboard")
            s.pressPart("keys.first", "add shortcut")
            s.pictureOfSettings("keys-waiting-\(side)")
            s.pressSettings("cmd+t")
            s.pictureOfSettings("keys-clash-\(side)")
            s.openSettings("keyboard", size: NSSize(width: 480, height: 620))
            s.pressPart("keys.open", "Cmd O")
            s.pressSettings("alt+o")
            s.pictureOfSettings("keys-narrow-\(side)")
            s.settings.search("tab")
            s.pictureOfSettings("keys-search-\(side)")
        }
    }
}
