import AppKit
import BrowserCore
import TestFolders
import Testing
@testable import Browser

/// What the thirteenth review found in the window.
@MainActor @Suite(.serialized) struct ThirteenthReviewTests {
    private func trashed() async -> Stage {
        let t = TestFolder.ordinary()
        for n in ["a", "b", "c"] { t.file(".Trash/\(n).txt", n) }
        return await Stage.changing(t, at: ".Trash")
    }
    /// "d d" twice throws away two things elsewhere. In the Trash it must not delete for good.
    @Test func theUsualKeysDeleteNothingForGood() async {
        let s = await trashed()
        for _ in 0..<6 { Press.send("d", to: s.window) }
        await s.settle()
        #expect(s.question?.first == "Delete “a.txt” for good?" && s.has(".Trash/a.txt"))
        await s.press("escape d E e E")
        #expect(s.question?.first == "Empty the Trash?" && s.has(".Trash/a.txt"))
    }
    @Test func anOwnCommandNeedsFilesOnTheDisk() async {
        let t = TestFolder.ordinary()
        var z = MadeZip(); z.add("x/inner.txt", "hello")
        t.data("Documents/z.zip", z.bytes)
        t.file(".config/theke/commands.toml", "[m]\nname = \"Mine\"\nrun = [\"/usr/bin/true\", \"{files}\"]\nkey = \"cmd+shift+y\"\n")
        let s = await Stage.changing(t, at: "Documents/z.zip", vim: false)
        s.window.run(s.app.ownCommands[0]); await s.settle()
        #expect(s.outside.started.isEmpty && !s.status.contains("Mine"), "\(s.status)")
    }
    @Test(arguments: [true, false]) func theSmallestWindow(dark: Bool) async {
        let t = TestFolder.ordinary(), long = "A very long name of a file that somebody has written like a whole sentence, with a date 2026-12-24 until nothing fits.jpg"
        for d in ["Documents", "Empty"] { t.file(d + "/" + long, d); t.file(d + "/two.txt", d) }
        for i in 0..<30 { t.file("Many/IMG_\(1000 + i).jpg", "\(i)") }
        let s = await Stage.changing(t, at: "Documents", size: NSSize(width: 460, height: 320), dark: dark, vim: false), end = dark ? "dark" : "light"
        for names in [[long], [long, "two.txt"]] {
            s.window.start(.copy(names.map { t.path + "/Documents/" + $0 }, to: t.path + "/Empty"))
            #expect(await s.until { s.question != nil })
            #expect(s.window.question?.content.forAll == (names.count > 1))
            s.picture("small-conflict-\(names.count)-\(end)")
            #expect(s.window.question!.shownLines.count == 3 && !s.window.question!.shownLines.contains("…"), "\(s.window.question!.shownLines)")
            await s.press("escape")
        }
        s.window.go(t.path + "/Many"); await s.settle(); await s.press("cmd+a")
        s.window.run(.rename_many); await s.settle(); s.picture("small-many-\(end)")
    }
}
