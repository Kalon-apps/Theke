import AppKit
import Testing
import TestFolders
@testable import Browser

/// Pictures of everything where names and shortcuts are read, for looking at them. Drawn without a screen.
@Suite(.serialized) @MainActor struct NamesPictures {
    nonisolated static let folder = ProcessInfo.processInfo.environment["BROWSER_TEST_PICTURES"]
    private func keep(_ window: NSWindow, _ name: String) {
        guard let folder = NamesPictures.folder else { return }
        try? Snapshot.picture(of: window)?.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: folder + "/names-" + name + ".png"))
    }
    private func text(_ menu: NSMenu, _ indent: String = "") -> String {
        menu.items.map { indent + ($0.isSeparatorItem ? "--" : $0.title) + "\n" + ($0.submenu.map { text($0, indent + "    ") } ?? "") }.joined()
    }
    @Test(.enabled(if: NamesPictures.folder != nil), arguments: [("dark", true, 13.0, "", 900.0), ("light", false, 13, "", 900), ("large", true, 14, "CaskaydiaMono Nerd Font", 900), ("narrow", false, 14, "CaskaydiaMono Nerd Font", 640)])
    func pictures(name: String, dark: Bool, size: Double, font: String, width: Double) async {
        let config = "[keys]\nduplicate = [\"cmd+d\", \"cmd+shift+y\"]\n[look]\nfont_size = \(Int(size))\nfont = \"\(font)\"\n"
        let s = await Stage.changing(config: config, at: "Documents", size: NSSize(width: width + 100, height: 640), dark: dark, vim: false)
        keep(s.window.window, "window-" + name)
        await s.press("cmd+shift+p"); keep(s.window.window, "palette-" + name)
        await s.press("escape cmd+/"); keep(s.window.window, "overview-" + name)
        await s.press("escape down cmd+alt+backspace"); _ = await s.until { s.window.question != nil }; keep(s.window.window, "question-" + name)
        await s.press("escape cmd+a cmd+shift+r"); keep(s.window.window, "rename-" + name)
        await s.press("escape")
        for page in ["look", "colors", "files", "sides", "behaviour", "keyboard"] {
            s.openSettings(page)
            s.settings.window.setContentSize(NSSize(width: width, height: 700))
            keep(s.settings.window, "settings-\(page)-" + name)
        }
        // The rows about files, with several shortcuts.
        s.settings.list.focus(on: "keys.duplicate"); keep(s.settings.window, "shortcuts-focus-" + name)
        if name == "dark", let folder = NamesPictures.folder {
            s.window.pane.shown.setCursor(0)
            try? ("MENU BAR\n" + text(s.app.makeMainMenu()) + "\nMENU OF A FILE\n" + text(s.window.menuForRows()) + "\nMENU OF THE FOLDER\n" + text(s.window.menuForFolder())).write(toFile: folder + "/names-menus.txt", atomically: true, encoding: .utf8)
        }
    }
}
