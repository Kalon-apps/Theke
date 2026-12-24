import AppKit
import Testing
import TestFolders
@testable import Browser
@testable import BrowserCore

@Suite(.serialized) @MainActor struct AboutTests {
    @Test func saysWhatTheProgramIs() async {
        let s = await Stage(.ordinary(), at: "Downloads", vim: false)
        s.window.run(.about)
        let text = s.window.about?.accessibilityValue() as? String ?? ""
        for part in ["Theke", "Θήκη", "a case, box or chest", "Version", "MIT", "Thyra", "Luciole"] { #expect(text.contains(part), "\(part)") }
        // No vase like this one was found, so nothing may say that it is a copy.
        #expect(!text.lowercased().contains("copied") && !text.lowercased().contains("copy of"))
    }
    @Test func anyKeyPutsItAwayAndDoesNothingElse() async {
        let s = await Stage(.ordinary(), at: "Downloads", vim: false)
        for key in ["escape", "a", "return", "down"] {
            s.window.run(.about)
            await s.press(key)
            #expect(s.window.about == nil && s.pane.finding == nil && s.folder == "/Downloads" && s.outside.notes.isEmpty, "\(key)")
        }
        s.window.run(.about)
        await s.press("cmd+t")
        #expect(s.window.about == nil && s.window.panes.count == 2)
    }
    @Test func itsLinksGoToTheProjectAndTheTexts() async {
        let s = await Stage(.ordinary(), at: "Downloads", vim: false)
        s.window.run(.about)
        for zone in s.window.about!.zones { zone.action() }
        #expect(s.outside.notes.contains { $0.contains("github.com") } == false, "a link is told by its path in the notes")
        #expect(s.window.about!.zones.map(\.name) == ["Project on GitHub", "Licence", "Credits"])
        #expect(Product.home == "https://github.com/Kalon-apps/Theke" && s.outside.notes.first == "open /Kalon-apps/Theke")
    }
    @Test func pictures() async {
        AboutView.icon = NSImage(contentsOf: URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../assets/AppIcon.icns"))
        for (name, size, dark) in [("about-dark", NSSize(width: 1000, height: 640), true), ("about-light", NSSize(width: 1000, height: 640), false), ("about-narrow", NSSize(width: 740, height: 940), false), ("about-small", NSSize(width: 460, height: 320), true)] {
            let s = await Stage(.ordinary(), at: "Downloads", size: size, dark: dark, vim: false)
            s.window.run(.about)
            s.picture(name)
            for zone in s.window.about!.zones { #expect(s.window.about!.bounds.insetBy(dx: 0, dy: 10).contains(zone.rect), "\(name) \(zone.name)") }
        }
    }
}
