import AppKit
import Testing
import TestFolders
@testable import Browser
@testable import BrowserCore

/// The usual keys: letters type a name, everything else is done with arrows and Cmd.
@Suite(.serialized) @MainActor struct NormalKeysTests {
    private func home() -> TestFolder {
        let t = TestFolder.ordinary()
        for name in ["banana.txt", "apple.txt", "Äpfel.txt", "all plans.txt", "zebra.txt"] { t.file("Fruit/" + name, name) }
        t.file("Fruit/attic/box.txt", "box")
        t.file("Fruit/my attic/box.txt", "box")
        return t
    }

    @Test func noLetterDoesAnything() async {
        let s = await Stage.changing(home(), at: "Fruit", vim: false)
        let before = s.rows
        for letter in "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789.,:;!?*+~/-_" {
            await s.press(String(letter))
            #expect(s.window.top.typed == String(letter) && s.window.question == nil && s.window.keysView == nil && s.folder == "/Fruit", "\(letter)")
            await s.press("escape")
            #expect(s.window.top.editing == nil && s.pane.finding == nil && s.rows == before, "\(letter)")
        }
        #expect(s.outside.notes.isEmpty && s.window.panes.count == 1)
    }
    @Test func typingMarksTheNameThatStartsWithIt() async {
        let s = await Stage(home(), at: "Fruit", vim: false)
        await s.press("a")
        #expect(s.cursor == "attic" && s.rows.contains("banana.txt") && !s.rows.contains("zzz"))
        await s.press("p")
        #expect(s.cursor == "Äpfel.txt" && s.window.top.typed == "ap")
        // Capitals and accents don't count, and one can go back.
        await s.press("backspace backspace z")
        #expect(s.rows == ["zebra.txt"] && s.cursor == "zebra.txt" && s.window.top.typed == "z")
        await s.press("escape")
        await s.press("all")
        await s.press("space")
        await s.press("pl")
        #expect(s.window.top.typed == "all pl" && s.cursor == "all plans.txt")
    }
    @Test func returnGoesIntoTheFolderOrOpensTheFile() async {
        let s = await Stage(home(), at: "Fruit", vim: false)
        await s.press("at"); await s.press("return")
        #expect(s.folder == "/Fruit/attic" && s.rows == ["box.txt"] && s.pane.finding == nil && s.window.top.editing == nil)
        await s.press("left")
        #expect(s.folder == "/Fruit" && s.cursor == "attic")
        await s.press("ban"); await s.press("return")
        #expect(s.outside.notes == ["open \(s.home.path)/Fruit/banana.txt"])
        #expect(s.pane.finding == nil && s.rows.count == 7 && s.cursor == "banana.txt", "all are there again, and the file is marked")
        await s.press("qqq"); await s.press("return")
        #expect(s.outside.notes.count == 1 && s.folder == "/Fruit")
    }
    @Test func arrowsGoToTheFilesAndLettersGoOn() async {
        let s = await Stage(home(), at: "Fruit", vim: false)
        await s.press("a"); await s.press("down")
        #expect(s.window.top.editing == nil && s.pane.finding?.text == "a" && s.cursor == "my attic")
        await s.press("p")
        #expect(s.window.top.typed == "ap" && s.cursor == "Äpfel.txt")
        await s.press("down backspace")
        #expect(s.window.top.typed == "a", "also with the arrows in between")
        await s.press("backspace")
        #expect(s.window.top.editing == nil && s.pane.finding == nil && s.rows.count == 7)
        await s.press("backspace")
        #expect(s.folder == "/Fruit", "without a text it does nothing")
        await s.press("att"); await s.press("right")
        #expect(s.folder == "/Fruit/attic" && s.pane.finding == nil)
        await s.press("b"); await s.press("left")
        #expect(s.folder == "/Fruit")
    }
    @Test func copyMeansTheFileThatWasTyped() async {
        let s = await Stage(home(), at: "Fruit", vim: false)
        await s.press("ban"); await s.press("cmd+c")
        #expect(s.outside.notes == ["copy files \(s.home.path)/Fruit/banana.txt"])
    }
    @Test func theFieldOfTheFilterKeepsItsOwnArrows() async {
        let s = await Stage(home(), at: "Fruit", vim: false)
        await s.press("cmd+f"); await s.press("ban"); await s.press("left")
        #expect(s.folder == "/Fruit" && s.window.top.editing == .find)
        await s.press("backspace backspace backspace")
        #expect(s.window.top.editing == .find)
        await s.press("return")
        #expect(s.window.top.editing == nil)
    }
    @Test func spaceIsThePreviewOnlyWhenNothingIsTyped() async {
        let s = await Stage(home(), at: "Fruit", vim: false)
        #expect(s.app.keyMap.command(for: KeySequence(keys: "space")!) == .quick_preview)
        await s.press("space")
        #expect(s.window.top.editing == nil && s.pane.finding == nil)
    }
    @Test func renamingWithTheKeysOfTheOwner() async {
        let s = await Stage.changing(home(), at: "Fruit", vim: false)
        await s.press("ban"); await s.press("cmd+r")
        #expect(s.window.renaming != nil)
        await s.press("kiwi"); await s.press("return")
        #expect(s.has("Fruit/kiwi.txt") && !s.has("Fruit/banana.txt"))
    }
    @Test func theMenuShowsTheKeysOfTheMode() async {
        let normal = await Stage.changing(home(), at: "Fruit", vim: false), vim = await Stage.changing(home(), at: "Fruit")
        for s in [normal, vim] {
            let file = s.app.makeMainMenu().items.first { $0.title == "File" }!.submenu!
            let line = file.items.first { $0.title == "Rename" }!
            #expect(line.keyEquivalent == "r" && line.keyEquivalentModifierMask == .command)
        }
        func keys(_ s: Stage, _ title: String) -> [String] { KeysView.groups(s.app.keyMap).flatMap(\.rows).first { $0.title == title }?.keys ?? [] }
        #expect(keys(normal, "Move Down") == ["Down Arrow"] && keys(vim, "Move Down") == ["J", "Down Arrow"])
        #expect(keys(normal, "Go to Tab 1 to 8") == ["Cmd + 1 to 8"] && keys(normal, "Sort by Size").isEmpty)
    }
}

/// Cmd+Shift+P: every command with its keys.
@Suite(.serialized) @MainActor struct PaletteTests {
    @Test(arguments: [false, true]) func everyCommandIsThereWithItsKeys(vim: Bool) async {
        let s = await Stage.changing(at: "Downloads", vim: vim)
        await s.press("cmd+shift+p")
        let palette = s.window.palette!
        #expect(Set(palette.shown) == Set(Command.all.filter { $0 != .command_palette && !$0.isOnlyAKey }))
        #expect(palette.found.first { $0.id == "rename" }?.detail == (vim ? "R" : "Cmd + R"))
        await s.press("escape")
        #expect(s.window.palette == nil && s.folder == "/Downloads")
    }
    @Test func typingFindsAndReturnRuns() async {
        let s = await Stage(.ordinary(), at: "Downloads", vim: false)
        await s.press("cmd+shift+p"); await s.press("size")
        #expect(s.window.palette?.shown == [.sort_size, .group_size, .folder_sizes, .usual_zoom], "what is found by its title comes first")
        await s.press("return")
        #expect(s.window.palette == nil && s.pane.shown.sort.key == .size && s.pane.finding == nil)
        await s.press("cmd+shift+p"); await s.press("ta b")
        #expect(s.window.palette?.shown.first == .new_tab && s.window.palette?.shown.last == .last_tab, "what is only a key comes last")
        await s.press("escape")
        await s.press("cmd+shift+p"); await s.press("ta b"); await s.press("space"); await s.press("new")
        #expect(Set(s.window.palette!.shown) == [.new_tab, .open_in_tab, .tab_to_window])
        await s.press("down up return")
        #expect(s.window.panes.count == 2)
        await s.press("cmd+shift+p"); await s.press("redo")
        #expect(s.window.palette?.shown == [.redo], "also by its name in the settings")
    }
    @Test func arrowsGoThroughTheListAndItScrolls() async {
        let s = await Stage(.ordinary(), at: "Downloads", vim: false)
        await s.press("cmd+shift+p")
        let palette = s.window.palette!
        await s.press("up")
        #expect(palette.chosen == palette.shown.count - 1, "round the end")
        #expect(palette.zones.contains { $0.isOn }, "what is marked is in view")
        await s.press("down down")
        #expect(palette.chosen == 1)
    }
    @Test func otherKeysCloseItFirst() async {
        let s = await Stage(.ordinary(), at: "Downloads", vim: false)
        await s.press("cmd+shift+p cmd+t")
        #expect(s.window.palette == nil && s.window.panes.count == 2)
        await s.press("cmd+shift+p cmd+shift+p")
        #expect(s.window.palette == nil)
        await s.press("cmd+shift+p cmd+up")
        #expect(s.window.palette != nil && s.folder == "/Downloads")
    }
    @Test func itActsOnWhatWasTyped() async {
        let s = await Stage(.ordinary(), at: "Downloads", vim: false)
        await s.press("two"); await s.press("cmd+shift+p"); await s.press("copy space the space name"); await s.press("return")
        #expect(s.outside.notes == ["copy two.zip"])
    }
    @Test func whatIsSwitchedOffIsPaleAndSaysHow() async {
        let s = await Stage(.ordinary(), at: "Downloads", vim: false)
        await s.press("cmd+shift+p"); await s.press("rename")
        #expect(s.window.palette?.shown == [.rename, .rename_many] && s.app.settings.isOff(.rename) && !s.app.settings.isOff(.copy_files))
        await s.press("return")
        #expect(s.status.contains("under General") && s.window.renaming == nil)
    }
    @Test func pictures() async {
        for (name, size, dark) in [("palette-wide-dark", NSSize(width: 1000, height: 640), true), ("palette-wide-light", NSSize(width: 1000, height: 640), false), ("palette-narrow", NSSize(width: 740, height: 940), true), ("palette-small", NSSize(width: 460, height: 320), false)] {
            let s = await Stage(.ordinary(), at: "Downloads", size: size, dark: dark, vim: false)
            await s.press("cmd+shift+p")
            s.picture(name)
            if name == "palette-wide-light" { await s.press("new"); s.picture(name + "-new"); await s.press("xx"); s.picture(name + "-none") }
        }
        let s = await Stage(.ordinary(), at: "Downloads", vim: false)
        await s.press("t")
        s.picture("typing-a-name")
    }
}
