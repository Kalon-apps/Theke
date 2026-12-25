import AppKit
import BrowserCore
@testable import FileWorker
import TestFolders
import Testing
@testable import Browser

/// Compressing and extracting as the user sees and presses them.
@MainActor @Suite struct ArchivesWindowTests {
    @Test func thereAndBack() async {
        let s = await Stage.changing(at: "Documents", vim: false)
        s.window.go(s.home.path + "/Documents", item: "Notes"); await s.settle()
        await s.press("cmd+alt+z")
        #expect(s.selected == ["Notes.zip"] && s.status == "Compressed “Notes” into “Notes.zip”", "\(s.selected) \(s.status)")
        await s.press("cmd+alt+x")
        #expect(s.selected == ["Notes 2"] && s.status == "Extracted “Notes.zip” to “Documents”", "\(s.selected) \(s.status)")
        #expect(s.home.text("Documents/Notes 2/b.txt") == "b")
        await s.press("cmd+z cmd+z")
        #expect(s.rows == ["Notes", "plan.txt"], "\(s.rows)")
    }
    @Test func severalBecomeOneArchive() async {
        let s = await Stage.changing(at: "Documents", vim: false)
        await s.press("cmd+a cmd+alt+z")
        #expect(s.selected == ["Archive.zip"] && s.status == "Compressed 2 items into “Archive.zip”", "\(s.selected) \(s.status)")
        await s.press("cmd+alt+x")
        #expect(s.selected == ["Archive"] && s.has("Documents/Archive/Notes/a.md") && s.has("Documents/Archive/plan.txt"))
    }
    @Test func whatIsFoundInSeveralFoldersComesTogetherHere() async {
        let s = await Stage.changing(vim: false)
        s.home.file("Empty/plan b.txt", "b")
        s.haveBeen(in: "Documents", "Empty")
        await s.press("cmd+shift+f plan return")
        #expect(s.rows.sorted() == ["plan b.txt", "plan.txt"], "\(s.rows)")
        await s.press("cmd+a cmd+alt+z")
        #expect(s.has("Archive.zip"), "\(s.rows) \(s.status)")
    }
    @Test func noArchiveSaysSo() async {
        let s = await Stage.changing(at: "Documents", vim: false)
        s.window.go(s.home.path + "/Documents", item: "plan.txt"); await s.settle()
        await s.press("cmd+alt+x")
        #expect(s.status == "Failed. “plan.txt”: it is not an archive, or its format is not supported", "\(s.status) \(s.question ?? [])")
    }
    @Test func nothingHappensWhileChangingIsOff() async {
        let s = await Stage(.ordinary(), at: "Documents", vim: false)
        await s.press("down cmd+alt+z")
        #expect(s.rows == ["Notes", "plan.txt"] && !s.has("Documents/Notes.zip"))
    }

    @Test func theKindAndTheNameAreAsked() async {
        let s = await Stage.changing(at: "Documents")
        s.window.go(s.home.path + "/Documents", item: "Notes"); await s.settle()
        await s.press("c Z")
        #expect(s.question == ["Compress “Notes”"] && s.window.question?.typed == "Notes")
        await s.press("tab return")
        #expect(s.selected == ["Notes.tar.gz"], "\(s.rows) \(s.status)")
        #expect(runTool("/usr/bin/bsdtar", ["-tf", "Notes.tar.gz"], in: s.home.path + "/Documents").contains("Notes/a.md"))
        s.window.go(s.home.path + "/Documents", item: "Notes"); await s.settle()
        await s.press("c Z tab return")
        #expect(s.window.question?.complaint == "An item named “Notes.tar.gz” already exists")
        // An ending that is typed is the kind, whatever is marked.
        s.window.question?.subviews.compactMap { $0 as? NSTextField }.first?.stringValue = ""
        await s.press("return")
        #expect(s.window.question?.complaint == "Enter a name")
        await s.press("small.tar.xz return")
        #expect(s.selected == ["small.tar.xz"], "\(s.rows) \(s.status)")
        #expect(FileManager.default.contents(atPath: s.home.path + "/Documents/small.tar.xz")?.starts(with: [0xfd, 0x37, 0x7a, 0x58, 0x5a]) == true)
    }
    /// An archive can be put into another one, and then its own ending says nothing.
    @Test func anArchiveInAnArchive() async {
        let s = await Stage.changing(at: "Downloads")
        s.window.go(s.home.path + "/Downloads", item: "two.zip"); await s.settle()
        await s.press("c Z return")
        #expect(s.selected == ["two.zip.zip"], "\(s.rows) \(s.window.question?.complaint ?? "")")
        s.window.go(s.home.path + "/Downloads", item: "two.zip"); await s.settle()
        await s.press("c Z tab return")
        #expect(s.selected == ["two.zip.tar.gz"], "\(s.rows)")
    }
    @Test func extractSomewhereElse() async {
        let s = await Stage.changing(at: "Documents")
        s.window.go(s.home.path + "/Documents", item: "Notes"); await s.settle()
        await s.press("c z c X")
        #expect(s.window.palette?.found.contains { $0.title == "Downloads" } == true && s.window.palette?.found.contains { $0.title == "Trash" } == false, "\(s.window.palette?.found.map(\.title) ?? [])")
        await s.press("downl return")
        #expect(s.has("Downloads/Notes/a.md") && s.status == "Extracted “Notes.zip” to “Downloads”", "\(s.status)")
        // A path, which is completed.
        await s.press("c X ~/Em")
        #expect(s.window.palette?.found.map(\.title) == ["~/Empty"], "\(s.window.palette?.found.map(\.title) ?? [])")
        await s.press("return")
        #expect(s.has("Empty/Notes/a.md"), "\(s.status)")
        await s.press("c X ~/nowhere")
        #expect(s.window.palette?.found.isEmpty == true)
        await s.press("return escape")
        s.window.extract([s.home.path + "/Documents/Notes.zip"], to: s.home.path + "/nowhere"); await s.settle()
        #expect(s.status == "Failed. “nowhere”: it no longer exists", "\(s.status) \(s.question ?? [])")
    }

    /// Asked again while it is wrong. What was typed is not to be seen, and nothing is left when nobody knows it.
    @Test func aPassword() async throws {
        let s = await Stage.changing(at: "Documents", vim: false)
        runTool("/usr/bin/zip", ["-q", "-P", "geheim", "locked.zip", "plan.txt"], in: s.home.path + "/Documents")
        s.home.remove("Documents/plan.txt")
        s.window.go(s.home.path + "/Documents", item: "locked.zip"); await s.settle()
        s.pane.refresh(selecting: ["locked.zip"]); await s.settle()
        await s.press("cmd+alt+x")
        #expect(s.question == ["“locked.zip” is password-protected"], "\(s.question ?? []) \(s.status)")
        let field = try #require(s.window.question?.subviews.compactMap { $0 as? NSTextField }.first)
        #expect(field is NSSecureTextField)
        await s.press("return")
        #expect(s.window.question?.complaint == "Enter the password, or press Esc to cancel")
        await s.press("x return")
        #expect(s.question == ["“locked.zip” is password-protected", "The password is incorrect."], "\(s.question ?? []) \(s.status)")
        await s.press("escape")
        #expect(s.question == nil && !s.has("Documents/plan.txt"))
        await s.press("cmd+alt+x g e h e i m return")
        #expect(s.home.text("Documents/plan.txt") == "plan" && s.selected == ["plan.txt"], "\(s.question ?? []) \(s.status)")
    }
    /// The others are done, and then the password is asked for.
    @Test func onlyOneOfThemHasAPassword() async {
        let s = await Stage.changing(at: "Documents", vim: false)
        runTool("/usr/bin/zip", ["-q", "-P", "geheim", "a.zip", "plan.txt"], in: s.home.path + "/Documents"); runTool("/usr/bin/zip", ["-q", "b.zip", "plan.txt"], in: s.home.path + "/Documents")
        s.pane.refresh(selecting: ["a.zip", "b.zip"]); await s.settle()
        #expect(s.selected == ["a.zip", "b.zip"], "\(s.rows)")
        await s.press("cmd+alt+x")
        #expect(s.has("Documents/plan 2.txt") && s.question == ["“a.zip” is password-protected"], "\(s.question ?? []) \(s.status)")
    }
}

/// BROWSER_TEST_PICTURES=/some/folder swift test --filter ArchivesPictures
@MainActor @Suite(.enabled(if: ProcessInfo.processInfo.environment["BROWSER_TEST_PICTURES"] != nil)) struct ArchivesPictures {
    @Test(arguments: [true, false]) func all(dark: Bool) async {
        let s = await Stage.changing(at: "Documents", dark: dark, vim: false), end = dark ? "dark" : "light"
        runTool("/usr/bin/zip", ["-q", "-P", "geheim", "locked.zip", "plan.txt"], in: s.home.path + "/Documents")
        s.pane.refresh(selecting: ["locked.zip"]); await s.settle()
        await s.press("cmd+alt+x x"); s.picture("password-" + end)
        await s.press("return"); s.picture("password-wrong-" + end)
        await s.press("escape cmd+a cmd+alt+z"); s.picture("compressed-" + end)
        await s.press("cmd+shift+p compress")
        await s.press("escape")
        s.window.archive(.compress_as); await s.settle(); s.picture("compress-as-" + end)
        await s.press("tab tab"); s.picture("compress-as-xz-" + end)
        await s.press("return escape")
        s.pane.refresh(selecting: ["Archive.zip"]); await s.settle()
        s.window.archive(.extract_to); await s.settle(); s.picture("extract-to-" + end)
        await s.press("~/Do"); s.picture("extract-to-path-" + end)
        await s.press("escape")
    }
}
