import AppKit
import Testing
import TestFolders
@testable import Browser
@testable import BrowserCore

/// What the settings for the shape of the window, for clicks and for keys do.
@Suite(.serialized) @MainActor struct SettingsEffectsTests {
    private func stage(_ general: String = "", _ rest: String = "", at folder: String = "Downloads", vim: Bool = false) async -> Stage {
        await Stage(.ordinary(), config: "[general]\n\(general)\n\(rest)", at: folder, vim: vim)
    }
    private func right(_ view: NSView) -> CGFloat { view.frame.maxX }

    @Test func theSpaceAroundTheFiles() async {
        for space in [0.0, 8, 20] {
            let s = await stage("", "[look]\nspacing = \(space)\n[sidebar]\nshow = false\n"), root = s.window.root.bounds
            #expect(s.window.card.frame == CGRect(x: space, y: TopBar.height, width: root.width - 2 * space, height: root.height - TopBar.height - space))
        }
    }
    @Test func thePreviewAtTheOtherSide() async {
        let s = await stage("", "[preview]\nside = \"left\"\nwidth = 300\n"), w = s.window!
        #expect(w.preview.frame.minX == 0 && w.preview.frame.width == 300)
        #expect(w.tabs.frame.minX == 300 && w.header.frame.minX == 300 && w.list.scroll.frame.minX == 300 && right(w.list.scroll) == w.card.bounds.width)
        s.picture("preview-left")
        // The strip that is dragged stands between it and the files.
        #expect(w.preview.grip.maxX == 300 && w.preview.width(at: 320) == 320)
        s.app.change { $0.previewSide = .right }
        #expect(right(w.preview) == w.card.bounds.width && w.list.scroll.frame.minX == 0 && w.preview.grip.minX == 0 && w.preview.width(at: -20) == 320)
    }
    @Test func transparencyIsOnlyThereWhenItIsWanted() async {
        let s = await stage(), w = s.window!
        func glass() -> NSVisualEffectView? { w.root.subviews.compactMap { $0 as? NSVisualEffectView }.first }
        func set(_ percent: String) { _ = try? s.app.set([.init(section: "look", name: "transparency", value: percent)]) }
        #expect(glass() == nil && w.window.isOpaque && w.root.color.alpha == 1)
        set("40")
        #expect(glass() === w.root.subviews.first && !w.window.isOpaque && w.window.backgroundColor == .clear)
        #expect(glass()?.frame == w.root.bounds && w.card.color.alpha == 1, "the files stay on solid ground")
        set("0")
        #expect(glass() == nil && w.window.isOpaque && w.root.color.alpha == 1)
    }
    @Test func aDoubleClickOpensATab() async {
        let s = await stage("double_click = \"tab\"", at: ""), w = s.window!, row = w.pane.shown.row(named: "Downloads")!
        w.rows(w.list, opened: row)
        await s.settle()
        #expect(w.panes.count == 2 && w.panes.contains { $0.folder.hasSuffix("/Downloads") })
    }
    @Test func returnChangesTheName() async {
        let s = await stage("file_changes = true\nreturn_key = \"rename\"")
        await s.press("down return")
        #expect(s.window.renaming != nil)
        await s.press("escape")
        #expect(s.app.keyMap.keys(for: .open).contains(KeySequence(keys: "cmd+down")!))
        // Where nothing can be renamed it opens, and in the sidebar as well.
        let off = await stage("return_key = \"rename\"")
        #expect(off.app.keyMap.command(for: KeySequence(keys: "return")!) == .open)
        s.window.run(.switch_area)
        await s.press("return")
        #expect(s.window.renaming == nil)
    }
    @Test func typingJumpsToAName() async {
        let t = TestFolder.ordinary()
        for name in ["alpha", "my file.txt", "my notes.txt", "mz", "Écru"] { t.file("Jump/" + name) }
        let s = await Stage(t, config: "[general]\ntyping = \"jump\"\n", at: "Jump", vim: false), all = s.rows.count
        await s.press("m")
        #expect(s.selected == ["my file.txt"] && s.rows.count == all && s.window.pane.finding == nil)
        // A space belongs to the name while one types, and shows the file otherwise.
        await s.press("y space n")
        #expect(s.selected == ["my notes.txt"])
        s.window.jumped = nil
        await s.press("e")
        #expect(s.selected == ["Écru"])
        await s.press("x")
        #expect(s.selected == ["Écru"] && s.window.status.content.left.contains("“ex”"), "\(s.window.status.content.left)")
    }
    @Test func theTrashAsksIfItShould() async {
        let s = await stage("file_changes = true\nask_before_trash = true")
        await s.press("down cmd+backspace")
        let name = s.selected[0]
        #expect(s.question?.first == "Move “\(name)” to the Trash?" && s.has("Downloads/" + name))
        await s.press("escape")
        #expect(s.question == nil && s.has("Downloads/" + name))
        #expect(s.window.dropped([s.home.path + "/Downloads/" + name], on: s.home.path + "/.Trash", [.move, .copy]))
        await s.settle()
        #expect(s.question != nil, "also when it is dragged there")
        await s.press("return")
        await s.settle()
        #expect(!s.has("Downloads/" + name) && s.has(".Trash/" + name))
    }
}
