import AppKit
import BrowserCore
import TestFolders
import Testing
@testable import Browser

/// The menu bar and the menus of the right mouse button.
@Suite(.serialized) @MainActor struct MenuTests {
    private func home() -> TestFolder {
        let t = TestFolder.ordinary()
        t.folder("Downloads/Tool.app"); t.folder("Downloads/Photos"); t.file(".Trash/old.txt", "x")
        return t
    }
    private func lines(_ menu: NSMenu) -> [NSMenuItem] { menu.items.flatMap { [$0] + ($0.submenu.map(lines) ?? []) } }
    private func titles(_ menu: NSMenu) -> [String] { menu.items.map { $0.isSeparatorItem ? "-" : $0.title } }
    private func menu(_ s: Stage, _ names: String...) -> NSMenu {
        s.pane.shown.deselect()
        for name in names { let row = s.pane.shown.row(named: name)!; if s.pane.shown.selectedCount == 0 { s.pane.shown.setCursor(row) } else { s.pane.shown.toggle(row) } }
        return s.window.menuForRows()
    }

    @Test func everyCommandIsInTheMenuBar() async {
        let s = await Stage.changing(vim: false), all = lines(s.app.makeMainMenu()).compactMap { ($0 as? MenuLine)?.command }
        #expect(Set(all).count == all.count, "none is there twice")
        // Pressed as keys only, or in the menus as the ones of macOS.
        let others: Set<Command> = [.clear, .toggle_selection, .select_range, .switch_area, .show_menu,
                                    .undo, .redo, .cut_files, .copy_files, .paste, .select_all]
        #expect(Set(Command.all.filter { !$0.isOnlyAKey }).subtracting(all) == others)
    }
    /// As soon as a command is built it stands in its place.
    @Test func whatIsNotBuiltIsLeftOut() async {
        let s = await Stage.changing(home(), at: "Downloads", vim: false), missing = Command.allCases.first { !$0.isBuilt }
        let some = NSMenu.make("", [nil, MenuLine(.open, s.app), nil] + (missing.map { [MenuLine($0, s.app)] } ?? []) + [NSMenu.line("Empty", .make("", [])), nil, nil, MenuLine(.trash, s.app), nil])
        #expect(titles(some) == ["Open", "-", "Move to the Trash"])
        for menu in [s.app.makeMainMenu(), menu(s, "one.jpg"), menu(s, "Photos"), menu(s, "one.jpg", "two.zip"), s.window.menuForFolder()] {
            for one in [menu] + lines(menu).compactMap(\.submenu) {
                let all = titles(one)
                #expect(all.first != "-" && all.last != "-" && !zip(all, all.dropFirst()).contains { $0 == "-" && $1 == "-" }, "\(all)")
            }
            #expect(lines(menu).allSatisfy { ($0 as? MenuLine)?.command?.isBuilt != false })
        }
    }
    @Test func eachKindHasItsOwnMenu() async {
        let s = await Stage.changing(home(), at: "Downloads", vim: false)
        let file = titles(menu(s, "one.jpg")), folder = titles(menu(s, "Photos")), package = titles(menu(s, "Tool.app")), several = lines(menu(s, "one.jpg", "two.zip")).map(\.title)
        #expect(file.contains("Open with") && !file.contains("Open in a new tab") && !file.contains("Look inside"))
        #expect(folder.starts(with: ["Open", "Open in a new tab", "Open in a new window"]) && !folder.contains("Open with"))
        #expect(package.contains("Look inside") && package.contains("Open with"))
        #expect(several.contains("Copy the paths") && several.contains("Copy the names"))
        for menu in [file, folder, package] { #expect(menu.contains("Move to the Trash") && menu.contains("Rename") && menu.contains("Copy") && menu.last == "More") }
        #expect(lines(menu(s, "Photos")).contains { $0.title == "Pin" } && !lines(menu(s, "one.jpg")).contains { $0.title == "Pin" })
        let trash = menu(s, "one.jpg").items.first { $0.title == "Move to the Trash" }!
        #expect(trash.keyEquivalentModifierMask == .command, "the key stands beside it")
    }
    @Test func theTrashHasAMenuOfItsOwn() async {
        let s = await Stage.changing(home(), at: ".Trash", vim: false)
        let one = titles(menu(s, "old.txt")), folder = titles(s.window.menuForFolder())
        #expect(one.contains("Delete for good") && !one.contains("Move to the Trash") && !one.contains("Rename"))
        #expect(!folder.contains("New folder") && !folder.contains("Paste"))
    }
    @Test func whatIsInUseHasAMark() async {
        let s = await Stage(.ordinary(), at: "Downloads", vim: false), bar = s.app.makeMainMenu()
        s.window.run(.toggle_hidden); s.window.run(.sort_size)
        for menu in [s.window.menuForFolder(), bar.items.first { $0.title == "View" }!.submenu!] {
            for one in [menu] + lines(menu).compactMap(\.submenu) where one.delegate != nil { one.delegate!.menuNeedsUpdate!(one) }
            #expect(Set(lines(menu).filter { $0.state == .on }.map(\.title)).isSuperset(of: ["Hidden files", "View as list", "Sort by size", "Turn the order around"]))
            #expect(lines(menu).first { $0.title == "Sort by name" }?.state == .off)
        }
    }
    @Test func aPlaceInTheSidebar() async {
        let s = await Stage(home(), vim: false), rows = s.window.sidebar.rows, place = rows.first { $0.place.title == "Downloads" }!
        let menu = s.window.menu(for: place)!
        func press(_ title: String) { let line = menu.items.first { $0.title == title }!; _ = line.target?.perform(line.action) }
        press("Copy the path"); press("Show in Finder")
        #expect(s.outside.notes == ["copy \(place.place.path)", "reveal \(place.place.path)"])
    }
}
