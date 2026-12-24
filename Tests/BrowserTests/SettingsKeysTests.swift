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
            #expect(shown == s.app.keyMap.keys(for: command).map(\.symbols), "\(command)")
        }
    }
    @Test func aKeyIsChangedByPressingIt() async {
        let s = await Stage(.ordinary(), config: "# mine\n", vim: false)
        s.openSettings("keyboard")
        s.pressPart("keys.new_tab", "cmd t")
        #expect(s.settings.recording?.command == .new_tab)
        s.pressSettings("cmd+j")
        #expect(s.settings.recording == nil && keys(s, .new_tab) == ["cmd+j"] && s.config == "# mine\n\n[keys]\nnew_tab = [\"cmd+j\"]\n")
        // It works in the window at once, and the old one no longer.
        await s.press("cmd+j")
        #expect(s.window.panes.count == 2)
        await s.press("cmd+t")
        #expect(s.window.panes.count == 2)
        s.pressPart("keys.new_tab", "one more key")
        s.pressSettings("ctrl+shift+j")
        #expect(keys(s, .new_tab) == ["cmd+j", "ctrl+shift+j"])
        s.pressPart("keys.new_tab", "usual keys")
        #expect(keys(s, .new_tab) == ["cmd+t"] && s.config?.contains("new_tab") == false)
        s.settings.undo()
        #expect(keys(s, .new_tab) == ["cmd+j", "ctrl+shift+j"])
    }
    @Test func aKeyIsTakenAway() async {
        let s = await Stage(.ordinary(), config: "", vim: false)
        s.openSettings("keyboard")
        s.pressPart("keys.edit_path", "cmd l")
        s.pressPart("keys.edit_path", "Remove this key")
        #expect(keys(s, .edit_path) == ["cmd+shift+g"])
        s.settings.list.focus(on: "keys.edit_path")
        s.pressSettings("backspace")
        #expect(keys(s, .edit_path) == [] && s.config?.contains("edit_path = []") == true)
        s.pressPart("keys", "usual keys")
        #expect(s.app.settings.keys.isEmpty && keys(s, .edit_path) == ["cmd+l", "cmd+shift+g"])
    }
    @Test func aClashNamesTheOtherCommand() async {
        let s = await Stage(.ordinary(), config: "", vim: false)
        s.openSettings("keyboard")
        s.pressPart("keys.go_home", "one more key")
        s.pressSettings("cmd+t")
        #expect(line(s, .go_home)?.help == "⌘T belongs to “New tab”." && s.app.settings.keys.isEmpty)
        s.pressPart("keys.go_home", "Cancel")
        #expect(s.app.settings.keys.isEmpty && s.settings.recording == nil)
        s.pressPart("keys.go_home", "one more key")
        s.pressSettings("cmd+t")
        s.pressPart("keys.go_home", "Use it for Home")
        #expect(keys(s, .go_home) == ["cmd+shift+h", "cmd+t"] && keys(s, .new_tab) == [])
        // From one that has it in the file it is taken there, too; or else the file would have a mistake.
        s.pressPart("keys.go_root", "one more key")
        s.pressSettings("cmd+t")
        s.pressPart("keys.go_root", "Use it for The whole disk")
        #expect(keys(s, .go_root) == ["cmd+shift+c", "cmd+t"] && keys(s, .go_home) == ["cmd+shift+h"] && !s.app.isConfigWrong)
        #expect(s.app.settings.keys[.go_home] == nil, "it has its usual keys again")
    }
    @Test func keysOfOthersAreRefused() async {
        let s = await Stage(.ordinary(), config: "", vim: false)
        s.openSettings("keyboard")
        s.pressPart("keys.refresh", "one more key")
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
        s.pressPart("keys.go_root", "one more key")
        s.pressSettings("g q")
        #expect(keys(s, .go_root).last == "g q")
        s.pressPart("keys.go_root", "one more key")
        s.pressSettings("W")
        #expect(s.settings.recording != nil)
        #expect(await s.until { s.settings.recording == nil } && keys(s, .go_root).last == "W")
        // "g" alone would take all that begin with it.
        s.pressPart("keys.refresh", "one more key")
        s.pressSettings("g")
        #expect(await s.until { line(s, .refresh)?.help.contains(" more.") == true })
    }
    @Test func commandsAreFoundByNameAndByKey() async {
        let s = await Stage(.ordinary(), vim: false)
        s.openSettings("keyboard")
        for (text, command) in [("rename", Command.rename), ("shortcuts", .show_keys), ("⌘T", .new_tab), ("cmd+t", .new_tab), ("bin", .trash)] {
            s.settings.search(text)
            #expect(line(s, command) != nil, "\(text)")
        }
        s.settings.list.zones.last { $0.name.hasPrefix("Keyboard") }?.action()
        #expect(s.settings.query.isEmpty && line(s, .new_tab) != nil)
    }
    @Test func pictures() async {
        for dark in [true, false] {
            let s = await Stage(.ordinary(), config: "[keys]\ngo_desktop = [\"cmd+j\"]\n", dark: dark, vim: !dark), side = dark ? "dark" : "light"
            s.openSettings("keyboard")
            s.pressPart("keys.first", "one more key")
            s.pictureOfSettings("keys-waiting-\(side)")
            s.pressSettings("cmd+t")
            s.pictureOfSettings("keys-clash-\(side)")
            s.openSettings("keyboard", size: NSSize(width: 480, height: 620))
            s.pressPart("keys.open", "cmd o")
            s.pressSettings("alt+o")
            s.pictureOfSettings("keys-narrow-\(side)")
            s.settings.search("tab")
            s.pictureOfSettings("keys-search-\(side)")
        }
    }
}
