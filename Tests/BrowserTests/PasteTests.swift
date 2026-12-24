import AppKit
import BrowserCore
import TestFolders
import Testing
@testable import Browser

/// Pasting pictures and texts as files, and new files from templates.
@Suite(.serialized) @MainActor struct PasteTests {
    @Test func aTextAndAPictureBecomeFiles() async throws {
        let s = await Stage.changing(at: "Empty", vim: false)
        s.outside.content = .text("hello\n")
        await s.press("cmd+v")
        let name = try #require(s.rows.first)
        #expect(name.wholeMatch(of: #/Text \d{4}-\d\d-\d\d at \d\d\.\d\d\.txt/#) != nil && s.selected == [name], "\(name)")
        #expect(s.home.text("Empty/" + name) == "hello\n" && s.status == "Pasted “\(name)”", "\(s.status)")
        s.picture("pasted")
        await s.press("cmd+z")
        #expect(s.rows.isEmpty)

        let picture = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 4, pixelsHigh: 4, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                       isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        s.outside.content = .tiff(picture.tiffRepresentation!)
        await s.press("cmd+v")
        let made = try #require(s.rows.first)
        #expect(made.hasPrefix("Picture ") && made.hasSuffix(".png"))
        #expect(FileManager.default.contents(atPath: s.home.path + "/Empty/" + made)?.starts(with: [0x89, 0x50, 0x4e, 0x47]) == true)
        s.outside.content = .tiff(Data("no picture".utf8))
        await s.press("cmd+v")
        #expect(s.status == "The picture on the clipboard can't be read" && s.rows.count == 1)
    }
    @Test func filesComeFirstAndNothingIsSaid() async {
        let s = await Stage.changing(at: "Empty", vim: false)
        await s.press("cmd+v")
        #expect(s.status == "There is nothing to paste")
        s.outside.content = .text("t")
        s.outside.copyFiles([s.home.path + "/Downloads/one.jpg"])
        await s.press("cmd+v")
        #expect(s.rows == ["one.jpg"])
    }
    @Test func theSwitchOffMeansNoPasting() async {
        let s = await Stage(.ordinary(), at: "Empty", vim: false)
        s.outside.content = .text("t")
        await s.press("cmd+v")
        #expect(s.status.contains(Settings.whyOff) && s.rows.isEmpty)
    }
    @Test func whatIsTakenFromTheClipboard() {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        func put(_ all: [(NSPasteboard.PasteboardType, String)]) -> Clip? {
            board.clearContents()
            for (type, text) in all { board.setData(Data(text.utf8), forType: type) }
            return Clip(board)
        }
        #expect(put([]) == nil && put([(.string, "")]) == nil)
        #expect(put([(.png, "P"), (.tiff, "T")]) == .png(Data("P".utf8)))
        #expect(put([(.tiff, "T"), (.string, "https://example.org/a.jpg")]) == .tiff(Data("T".utf8)), "a browser adds the address")
        #expect(put([(.tiff, "T"), (.string, "a\tb")]) == .text("a\tb"), "a sheet adds a picture of its cells")
        #expect(put([(.string, "https://example.org")]) == .text("https://example.org"))
    }
    @Test(arguments: [true, false]) func aNewFileFromATemplate(dark: Bool) async throws {
        let home = TestFolder.ordinary()
        home.file(".config/theke/templates/Letter.txt", "Dear ")
        home.file(".config/theke/templates/script.sh", "#!/bin/sh\n")
        home.file("dotfiles/Meeting notes.md", "# Notes\n")
        home.link(".config/theke/templates/Meeting notes.md", to: home.path + "/dotfiles/Meeting notes.md")
        home.file(".config/theke/templates/.DS_Store", "x")
        home.folder(".config/theke/templates/a folder")
        let s = await Stage.changing(home, at: "Empty", dark: dark, vim: false)
        await s.press("cmd+alt+n")
        let question = try #require(s.window.question)
        #expect(question.choices.map(\.title) == ["Empty file", "Letter.txt", "Meeting notes.md", "script.sh"])
        await s.press("down")
        #expect(question.typed == "Letter.txt" && question.chosen == 1)
        s.picture(dark ? "templates" : "templates-light")
        await s.press("down")
        #expect(question.typed == "Meeting notes.md")
        await s.press("up up")
        #expect(question.typed == "" && question.choice == nil)
        await s.press("down down A d a")
        #expect(question.typed == "Ada.md")
        await s.press("return")
        #expect(s.rows == ["Ada.md"] && s.home.text("Empty/Ada.md") == "# Notes\n" && s.selected == ["Ada.md"], "\(s.rows)")
        #expect((try? FileManager.default.destinationOfSymbolicLink(atPath: s.home.path + "/Empty/Ada.md")) == nil)
    }
    @Test func withoutTemplatesTheQuestionIsAsBefore() async {
        let s = await Stage.changing(at: "Empty", vim: false)
        await s.press("cmd+alt+n")
        #expect(s.window.question?.choices.isEmpty == true)
        await s.press("x return")
        #expect(s.rows == ["x"] && s.home.text("Empty/x") == "")
    }
}
