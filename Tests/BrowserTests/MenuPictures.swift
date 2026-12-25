import AppKit
import BrowserCore
import Testing
import TestFolders
@testable import Browser

/// Pictures of open menus over their window, for looking at them. Drawn without a screen; the shadow, which macOS gives a window, is only like the real one.
@Suite(.serialized) @MainActor struct MenuPictures {
    nonisolated static let folder = ProcessInfo.processInfo.environment["BROWSER_TEST_PICTURES"]

    private func keep(_ s: Stage, _ name: String, over window: NSWindow? = nil) {
        guard let folder = MenuPictures.folder, let menu = s.app.popUpMenu else { return }
        let window = window ?? s.window.window, all = menu.levels.map(\.place).reduce(window.frame) { $0.union($1) }.insetBy(dx: -30, dy: -30)
        let picture = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(all.width * 2), pixelsHigh: Int(all.height * 2), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        picture.size = all.size
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: picture)
        NSColor.gray.setFill()
        NSRect(origin: .zero, size: all.size).fill()
        Snapshot.picture(of: window)?.draw(in: window.frame.offsetBy(dx: -all.minX, dy: -all.minY))
        for view in menu.levels {
            let one = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
            view.cacheDisplay(in: view.bounds, to: one)
            NSGraphicsContext.saveGraphicsState()
            let shadow = NSShadow()
            (shadow.shadowBlurRadius, shadow.shadowOffset, shadow.shadowColor) = (36, NSSize(width: 0, height: -16), .black.withAlphaComponent(0.45))
            shadow.set()
            one.draw(in: view.place.offsetBy(dx: -all.minX, dy: -all.minY), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: false, hints: nil)
            NSGraphicsContext.restoreGraphicsState()
        }
        NSGraphicsContext.current = nil
        try? picture.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: folder + "/menu-" + name + ".png"))
    }
    private func keys(_ text: String, _ s: Stage) { for key in text.split(separator: " ") { _ = s.app.popUpMenu?.handle(Press.event(KeyChord(String(key))!, in: s.window.window)!) } }
    private func rightClick(_ s: Stage, _ name: String?) {
        let list = s.window.list, r = name.map { list.rect(s.pane.shown.row(named: $0)!) } ?? CGRect(x: 200, y: 300, width: 100, height: 20)
        let at = list.convert(CGPoint(x: r.minX + 170, y: r.midY), to: nil)
        s.window.window.sendEvent(NSEvent.mouseEvent(with: .rightMouseDown, location: at, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!)
    }

    @Test(.enabled(if: MenuPictures.folder != nil), arguments: [("dark", true, 14.0, "CaskaydiaMono Nerd Font Mono", 3.0, 900.0), ("light", false, 14, "CaskaydiaMono Nerd Font Mono", 3, 900), ("usual", true, 13, "", 10, 900), ("large", false, 22, "CaskaydiaMono Nerd Font Mono", 3, 900), ("low", true, 14, "", 10, 420)])
    func pictures(name: String, dark: Bool, size: Double, font: String, radius: Double, height: Double) async {
        let config = "[look]\nfont_size = \(Int(size))\ncorner_radius = \(Int(radius))\nfont = \"\(font)\"\n"
        let s = await Stage.changing(config: config, at: "Downloads", dark: dark, vim: false)
        s.outside.screenOfTests.size.height = height
        s.window.window.setFrameOrigin(NSPoint(x: 60, y: 100))
        s.outside.fillServices = { menu in for title in ["New Terminal at Folder", "Open in Editor", "Send to Notes"] {
            let line = MenuLine(title) {}
            line.image = title == "Send to Notes" ? NSImage(systemSymbolName: "doc.on.doc", accessibilityDescription: nil) : nil
            menu.addItem(line)
        } }
        rightClick(s, "one.jpg"); keep(s, "file-" + name)
        keys("down down right down", s); keep(s, "open-with-" + name)
        keys("end right", s); keep(s, "always-" + name)
        rightClick(s, "one.jpg"); keys("end right", s); keep(s, "more-" + name)
        rightClick(s, nil); keys("s o r t right down", s); keep(s, "folder-" + name)
        rightClick(s, "one.jpg"); keys("s e r v right", s); keep(s, "services-" + name)
        s.window.header.menu(for: NSEvent()).map { s.app.popUp($0, around: CGRect(x: 300, y: 20, width: 0, height: 0), in: s.window.header) }
        keys("down down", s); keep(s, "headings-" + name)
        s.outside.needsContrast = true
        rightClick(s, "one.jpg"); keys("down down right", s); keep(s, "contrast-" + name)
        s.outside.needsContrast = false
        s.openSettings("look", size: NSSize(width: 700, height: 600))
        s.settings.window.setFrameOrigin(NSPoint(x: 60, y: 100))
        s.pressPart("look.font", s.settings.list.parts(of: "look.font")[0].part.name)
        keys("down", s); keep(s, "settings-" + name, over: s.settings.window)
    }
    @Test(.enabled(if: MenuPictures.folder != nil), arguments: [true, false]) func whatIsTurnedOffAndVim(dark: Bool) async {
        let s = await Stage(.ordinary(), config: "[look]\nfont_size = 14\ncorner_radius = 3\nfont = \"CaskaydiaMono Nerd Font Mono\"\n", at: "Downloads", dark: dark)
        s.window.window.setFrameOrigin(NSPoint(x: 60, y: 200))
        rightClick(s, "one.jpg"); keep(s, "off-vim-" + (dark ? "dark" : "light"))
    }
}
