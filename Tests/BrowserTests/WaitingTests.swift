import AppKit
import BrowserCore
import Testing
@testable import Browser

/// As long as the program may not change files it shows what it will be able to do, and says why it waits.
@Suite(.serialized) @MainActor struct WaitingTests {
    @Test(arguments: [false, true]) func theMenusHaveEverythingInItsPlace(mayChange: Bool) async {
        let s = mayChange ? await Stage.changing(at: "Downloads", vim: false) : await Stage(.ordinary(), at: "Downloads", vim: false)
        func check(_ menu: NSMenu, _ titles: [String]) {
            for title in titles { #expect(menu.items.first { $0.title == title }?.isEnabled == mayChange, "\(title) in \(menu.title)") }
            #expect(menu.items.filter { $0.title == Settings.whyOff }.count == (mayChange ? 0 : 1))
        }
        await s.press("down")
        check(s.app.makeMainMenu().items.first { $0.title == "File" }!.submenu!, ["New folder", "New empty file", "Rename", "Duplicate", "Move to the Trash", "Delete for good"])
        check(s.window.menuForRows(), ["Cut", "Rename", "Duplicate", "Move to the Trash", "Delete for good"])
        check(s.window.menuForFolder(), ["New folder", "New empty file", "Paste"])
        #expect(s.window.menuForRows().items.first { $0.title == "Copy" }!.isEnabled)
        await s.press("cmd+shift+p"); await s.press("trash")
        #expect(s.window.palette?.shown.first == .trash)
        s.picture(mayChange ? "command list" : "command list, waiting")
        if !mayChange { await s.press("return"); #expect(s.status.contains(Settings.whyOff)) }
    }
}
