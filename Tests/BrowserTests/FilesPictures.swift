import AppKit
import BrowserCore
import TestFolders
import Testing
@testable import Browser

/// Every state of changing files as a picture: BROWSER_TEST_PICTURES=/some/folder swift test --filter FilesPictures
@MainActor @Suite(.enabled(if: ProcessInfo.processInfo.environment["BROWSER_TEST_PICTURES"] != nil)) struct FilesPictures {
    @Test(arguments: [true, false], [NSSize(width: 1000, height: 640), NSSize(width: 740, height: 940)]) func all(dark: Bool, size: NSSize) async {
        let t = TestFolder.ordinary()
        for name in ["Letter to the landlord.pdf", "Budget 2026.numbers", "Holiday photos.zip", "notes.md"] { t.file("Documents/" + name, String(repeating: "x", count: name.count * 900)) }
        t.file("Empty/one.jpg", String(repeating: "m", count: 40_000), changed: 1_700_000_000)
        t.file("Empty/two.zip", "mine", changed: 50)
        let s = await Stage.changing(t, at: "Documents", size: size, dark: dark), end = (dark ? "dark" : "light") + "-\(Int(size.width))"
        await s.press("G k r"); s.picture("rename-" + end)
        await s.press("escape a H o u s e"); s.picture("newfolder-" + end)
        await s.press("backspace backspace backspace backspace backspace Notes return"); s.picture("nametaken-" + end)
        await s.press("escape j x k"); s.picture("cut-" + end)
        await s.press("d D"); s.picture("delete-" + end)
        await s.press("escape d d"); s.picture("trashed-" + end)
        s.window.go(t.path + "/Downloads"); await s.settle()
        await s.press("cmd+a y")
        s.window.go(t.path + "/Empty"); await s.settle()
        await s.press("p"); s.picture("conflict-" + end)
        await s.press("a"); s.picture("conflictall-" + end)
        await s.press("escape")
        t.remove("Downloads/one.jpg"); t.remove("Downloads/two.zip")
        await s.press("p"); s.picture("problems-" + end)
        await s.press("escape")
        s.window.status.content = .init(left: "Copy 1,204 items to “Holiday”  ·  IMG_2041.HEIC", right: "", progress: 0.42); s.picture("progress-" + end)
        await s.press("?"); s.picture("keys-" + end)
    }
}
