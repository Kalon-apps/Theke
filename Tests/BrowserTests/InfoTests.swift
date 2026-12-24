import AppKit
import BrowserCore
import TestFolders
import Testing
@testable import Browser

@Suite(.serialized) @MainActor struct InfoTests {
    private func press(_ s: Stage, _ name: String) async { let zone = s.window.info!.zones.first { $0.name == name }; #expect(zone?.isEnabled == true, "\(name)"); zone?.action(); await s.settle() }
    private func names(_ s: Stage) -> [String] { s.window.info?.zones.map(\.name) ?? [] }
    private func text(_ s: Stage) -> String { s.window.info?.accessibilityValue() as? String ?? "" }
    private func mode(_ s: Stage, _ name: String) -> Int { var t = stat(); lstat(s.home.path + "/" + name, &t); return Int(t.st_mode & 0o7777) }

    @Test(arguments: [true, false]) func aFile(dark: Bool) async {
        let s = await Stage.changing(at: "Downloads", dark: dark, vim: false)
        await s.press("cmd+i")
        #expect(text(s).contains("Size 1 byte") && text(s).contains("Where ~/Downloads") && text(s).contains("Changed 1 Jan 1970"))
        await press(s, "Locked, no")
        var t = stat(); lstat(s.home.path + "/Downloads/one.jpg", &t)
        #expect(t.st_flags & UInt32(UF_IMMUTABLE) != 0 && names(s).contains("Locked, yes") && s.window.info?.zones.first { $0.name == "You may read, yes" }?.isEnabled == false)
        await press(s, "Locked, yes")
        await press(s, "Everyone may read, yes")
        #expect(mode(s, "Downloads/one.jpg") == 0o640 && names(s).contains("Everyone may read, no"))
        await press(s, "You may run, no")
        #expect(mode(s, "Downloads/one.jpg") == 0o740)
        s.picture("info-file-" + (dark ? "dark" : "light"))
        // Undo works while it is open and shows at once.
        await s.press("cmd+z cmd+z")
        #expect(mode(s, "Downloads/one.jpg") == 0o644 && names(s).contains("Everyone may read, yes"))
        await s.press("cmd+i")
        #expect(s.window.info == nil && s.selected == ["one.jpg"])
    }
    @Test func theChecksumIsComparedWithTheClipboard() async {
        let s = await Stage.changing(at: "Downloads", vim: false), one = "6b86b273ff34fce19d6b804eff5a3f5747ada4eaa22f1d49c01e52ddb7875b4b"
        await s.press("cmd+i")
        #expect(!text(s).contains(one), "only when somebody wants it")
        await press(s, "Work out the SHA-256 checksum")
        #expect(text(s).contains(one))
        await press(s, "Copy the checksum")
        #expect(s.outside.notes == ["copy \(one)"])
        await press(s, "Compare with the clipboard")
        #expect(text(s).contains("There is no SHA-256 on the clipboard"))
        s.outside.clipboardText = "sha256: " + one.uppercased()
        await press(s, "Compare with the clipboard")
        #expect(text(s).contains("The same as on the clipboard"))
        s.picture("info-checksum-dark")
        s.outside.clipboardText = String(repeating: "0", count: 64)
        await press(s, "Compare with the clipboard")
        #expect(text(s).contains("Not the same as on the clipboard"))
    }
    @Test(arguments: [true, false]) func severalItems(dark: Bool) async {
        let s = await Stage.changing(at: "Documents", dark: dark, vim: false)
        chmod(s.home.path + "/Documents/plan.txt", 0o600)
        await s.press("cmd+a cmd+i")
        #expect(names(s).contains("Measure the size") && names(s).contains("Everyone may read, some"))
        await press(s, "Measure the size")
        #expect(text(s).contains("Size 14 bytes. "), "\(text(s))")
        s.picture("info-several-" + (dark ? "dark" : "light"))
        await press(s, "Everyone may read, some")
        #expect(mode(s, "Documents/plan.txt") == 0o604 && mode(s, "Documents/Notes") == 0o755)
        await press(s, "Everyone may read, yes")
        #expect(mode(s, "Documents/plan.txt") == 0o600 && mode(s, "Documents/Notes") == 0o751)
    }
    @Test func everythingWithTheKeysAlone() async {
        let s = await Stage.changing(at: "Downloads", vim: false)
        await s.press("cmd+i tab tab")
        #expect(s.window.info?.focus.map { names(s)[$0] } == "Locked, no")
        await s.press("down left down space")
        #expect(mode(s, "Downloads/one.jpg") == 0o664 && s.window.info?.focus.map { names(s)[$0].hasSuffix("may write, yes") } == true)
        await s.press("up up up return")
        #expect(s.window.palette != nil && s.window.info == nil, "the list of tags")
        await s.press("return escape")
        #expect(s.window.palette == nil && text(s).contains("Tags Red"))
        await s.press("escape")
        #expect(s.window.info == nil)
    }
    @Test func theFolderItselfAndALink() async {
        let t = TestFolder.ordinary(); t.link("Empty/way", to: "../Downloads")
        let s = await Stage.changing(t, at: "Empty", vim: false)
        await s.press("cmd+i")
        #expect(text(s).contains("Leads to ../Downloads") && !names(s).contains { $0.contains(" may ") }, "a link has no permissions of its own")
        await s.press("escape")
        s.window.showInfo(ofFolder: s.pane.folder, s.pane.title); await s.settle()
        #expect(s.window.info?.subject.title == "Empty" && text(s).contains("Where ~"))
        await press(s, "Measure the size")
        #expect(text(s).contains("Size 0 bytes, 1 item."))
    }
    /// In the smallest window everything can be scrolled to and reached with the keys.
    @Test func aSmallWindow() async {
        let s = await Stage.changing(at: "Downloads", size: NSSize(width: 460, height: 320), vim: false)
        await s.press("cmd+i")
        s.picture("info-small-top")
        let count = s.window.info!.zones.count
        #expect(s.window.info!.zones.last!.rect == .zero, "what can't be seen can't be pressed")
        for _ in 0..<count { await s.press("tab") }
        #expect(names(s)[s.window.info!.focus!] == "Work out the SHA-256 checksum" && s.window.info!.zones.last!.rect != .zero)
        s.picture("info-small")
    }
    @Test func whileFilesMayNotBeChangedItOnlyShows() async {
        let s = await Stage(.ordinary(), config: "[general]\nfile_changes = false\n", at: "Downloads", vim: false)
        await s.press("cmd+i")
        await press(s, "Everyone may read, yes")
        #expect(mode(s, "Downloads/one.jpg") == 0o644 && (s.status.contains(Settings.whyOff) || s.window.question != nil))
    }
}
