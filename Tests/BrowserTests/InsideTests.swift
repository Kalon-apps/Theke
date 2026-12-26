import AppKit
import BrowserCore
import TestFolders
import Testing
@testable import Browser

/// Looking into archives as if they were folders.
@MainActor @Suite(.serialized) struct InsideTests {
    /// A Home with "photos.zip" in Documents.
    private func home() -> TestFolder {
        let t = TestFolder.ordinary()
        var zip = MadeZip()
        zip.add("holiday/beach.txt", "sand\nand sea"); zip.add("holiday/deep/shell.md", "# A shell"); zip.add("list.txt", "1 2 3"); zip.add(".hidden", "h"); zip.add("holiday/", mode: 0o040755)
        zip.add("__MACOSX/._list.txt", "note"); zip.add("../out.txt", "bad")
        t.data("Documents/photos.zip", zip.bytes)
        return t
    }
    private func inside(_ config: String = "", vim: Bool = false, size: NSSize = NSSize(width: 1000, height: 640), dark: Bool = true) async -> Stage {
        let s = await Stage.changing(home(), config: config, at: "Documents", size: size, dark: dark, vim: vim)
        s.window.go(s.home.path + "/Documents", item: "photos.zip"); await s.settle()
        await s.press("return")
        return s
    }

    @Test func itFeelsLikeAFolder() async {
        let s = await inside()
        #expect(s.folder == "/Documents/photos.zip" && s.rows == ["holiday", "list.txt"], "\(s.folder) \(s.rows) \(s.status)")
        s.window.run(.toggle_hidden); await s.settle()
        #expect(s.rows == [".hidden", "holiday", "list.txt"] || s.rows == ["holiday", ".hidden", "list.txt"], "\(s.rows)")
        s.window.run(.toggle_hidden); await s.settle()
        s.window.moveTo(0); await s.press("return")
        #expect(s.folder == "/Documents/photos.zip/holiday" && s.rows == ["deep", "beach.txt"], "\(s.folder) \(s.rows)")
        await s.press("cmd+up")
        #expect(s.folder == "/Documents/photos.zip" && s.cursor == "holiday")
        await s.press("cmd+up")
        #expect(s.folder == "/Documents" && s.cursor == "photos.zip")
        await s.press("cmd+[ cmd+[")
        #expect(s.folder == "/Documents/photos.zip/holiday")
        #expect(!s.has("Documents/holiday") && s.outside.notes.isEmpty)
    }
    @Test func aDoubleClickLooksInsideToo() async {
        for (config, tabs) in [("", 1), ("[general]\ndouble_click = \"tab\"\n", 2)] {
            let s = await Stage(home(), config: config, at: "Documents", vim: false)
            s.window.rows(s.window.list, opened: s.rows.firstIndex(of: "photos.zip")!); await s.settle()
            #expect(s.window.panes.count == tabs && s.window.panes.contains { $0.folder.hasSuffix("/Documents/photos.zip") } && s.outside.notes.isEmpty, "\(s.outside.notes)")
        }
    }
    @Test func itWorksWhileChangingIsOff() async {
        let s = await Stage(home(), at: "Documents", vim: false)
        s.window.go(s.home.path + "/Documents", item: "photos.zip"); await s.settle()
        await s.press("return")
        #expect(s.rows == ["holiday", "list.txt"])
        await s.press("cmd+alt+x")
        #expect(!s.has("Documents/holiday") && !s.status.isEmpty)
    }
    @Test func inColumnsTheWayStaysInSight() async {
        let s = await inside()
        s.window.run(.view_columns)
        s.window.moveTo(0); await s.settle()
        #expect(s.pane.view == .columns && s.window.columns.shownRows.compactMap(s.window.columns.path).suffix(3).map(Paths.name) == ["Documents", "photos.zip", "holiday"], "\(s.window.columns.shownRows.compactMap(s.window.columns.path))")
        await s.press("right")
        #expect(s.folder == "/Documents/photos.zip/holiday")
    }
    @Test func searchGoesThroughAllOfIt() async {
        let s = await inside()
        await s.press("cmd+shift+f shell")
        #expect(s.rows == ["holiday/deep/shell.md"] || s.rows == ["shell.md"], "\(s.rows)")
        #expect(s.pane.chosenPaths.map { String($0.dropFirst(s.home.path.count)) } == ["/Documents/photos.zip/holiday/deep/shell.md"], "\(s.pane.chosenPaths)")
        await s.press("return cmd+alt+x")
        #expect(s.home.text("Documents/shell.md") == "# A shell", "\(s.status) \(s.question ?? [])")
    }

    @Test func onlyWhatIsSelectedComesOut() async {
        let s = await inside()
        s.window.moveTo(0); await s.settle()
        await s.press("cmd+alt+x")
        #expect(s.home.text("Documents/holiday/beach.txt") == "sand\nand sea" && s.has("Documents/holiday/deep/shell.md") && !s.has("Documents/list.txt"), "\(s.status) \(s.question ?? [])")
        #expect(s.folder == "/Documents/photos.zip", "one stays where one is")
        await s.press("cmd+z")
        #expect(!s.has("Documents/holiday"), "\(s.status)")
    }
    @Test func theButtonTakesOutEverything() async throws {
        let s = await inside()
        let bar = try #require(s.window.area.bar)
        #expect(bar.zones.map(\.name) == ["Extract All", "Extract 1 item"], "\(bar.zones.map(\.name))")
        bar.zones[0].action(); await s.settle()
        #expect(s.has("Documents/photos/holiday/beach.txt") && s.has("Documents/photos/list.txt") && s.status.contains("“../out.txt”: it would have ended up outside"), "\(s.status) \(s.question ?? [])")
        await s.press("cmd+up")
        #expect(s.window.area.bar == nil)
    }
    @Test func somewhereElse() async {
        let s = await inside(vim: true)
        await s.press("G c X")
        #expect(s.window.palette?.found.contains { $0.title == "photos.zip" } == false)
        await s.press("downl return")
        #expect(s.home.text("Downloads/list.txt") == "1 2 3", "\(s.status) \(s.question ?? [])")
    }
    /// Nothing in it can be changed, and every way to try says so.
    @Test func nothingInItCanBeChanged() async {
        let s = await inside()
        let before = FileManager.default.contents(atPath: s.home.path + "/Documents/photos.zip")
        for command in Command.all where !command.worksInArchive {
            s.window.say(""); s.window.run(command); await s.settle()
            #expect(s.status.hasPrefix("This item is in an archive."), "\(command): \(s.status)")
            #expect(s.question == nil && s.window.palette == nil && s.folder == "/Documents/photos.zip", "\(command)")
        }
        #expect(s.window.drop([s.home.path + "/Documents/plan.txt"], on: s.pane.folder, .every) == [])
        #expect(s.window.drop([s.home.path + "/Documents/plan.txt"], on: s.pane.folder + "/holiday", .every) == [])
        #expect(FileManager.default.contents(atPath: s.home.path + "/Documents/photos.zip") == before && s.outside.notes.isEmpty)
    }
    @Test func aFileInItSaysHowItComesOut() async {
        let s = await inside()
        s.window.moveTo(1); await s.press("return")
        #expect(s.status == "This item is in an archive. Option + Cmd + X extracts it" && s.outside.notes.isEmpty, "\(s.status)")
    }

    @Test func thePreviewShowsWhatIsInIt() async {
        let s = await inside()
        s.window.moveTo(1); await s.settle()
        #expect(s.window.preview.preview?.text == ["1 2 3"], "\(String(describing: s.window.preview.preview))")
        s.window.moveTo(0); await s.settle()
        #expect(s.window.preview.preview?.facts.contains { $0 == ("Contains", "2 items") } == true)
    }
    @Test func aPictureInIt() async throws {
        let t = home(), space = CGColorSpace(name: CGColorSpace.sRGB)!
        let made = try #require(CGContext(data: nil, width: 60, height: 40, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)?.makeImage())
        t.data("Pictures/red.png", try #require(NSBitmapImageRep(cgImage: made).representation(using: .png, properties: [:])))
        runTool("/usr/bin/bsdtar", ["-czf", "pictures.tar.gz", "Pictures"], in: t.path)
        let s = await Stage(t, config: "", vim: false)
        s.window.go(t.path + "/pictures.tar.gz/Pictures"); await s.settle()
        #expect(s.rows == ["red.png"] && s.window.preview.preview?.picture?.width == 60, "\(s.rows) \(s.status)")
    }
    /// A tar is updated by adding the new version at its end: the last one counts.
    @Test(arguments: ["cf", "czf"]) func ofAnUpdatedFileTheNewestVersionIsShown(way: String) async throws {
        let t = home()
        var tar = MadeTar()
        tar.add("a.txt", "only"); tar.add("d/", kind: "5", time: 1_600_000_000)
        for (i, text) in ["v1", "second", "the third"].enumerated() { tar.add("d/r.txt", text, time: 1_600_000_000 + i * 86400) }
        tar.add("d/", kind: "5", time: 1_700_000_000); tar.add("z.txt", "last")
        // A link that came first stays what is seen: nothing takes its place when it is extracted.
        tar.add("l", kind: "2", link: "a.txt"); tar.add("l", "a file")
        t.data("Documents/old.tar", way == "cf" ? tar.whole : packed(tar.whole, in: t))
        let s = await Stage.changing(t, config: "", at: "Documents/old.tar", vim: false)
        #expect(s.rows == ["d", "a.txt", "l", "z.txt"], "\(s.rows) \(s.status)")
        #expect(s.pane.model.listing.entries.first { $0.flags.contains(.folder) }?.modified == 1_700_000_000)
        for (item, text) in [("a.txt", "only"), ("z.txt", "last")] {
            s.window.moveTo(s.rows.firstIndex(of: item)!); await s.settle()
            #expect(s.window.preview.preview?.text == [text], "\(String(describing: s.window.preview.preview))")
        }
        s.window.moveTo(0); await s.press("return")
        #expect(s.rows == ["r.txt"])
        let preview = try #require(s.window.preview.preview)
        #expect(preview.text == ["the third"] && preview.facts.contains { $0 == ("Size", "9 bytes") }, "\(preview)")
        await s.press("cmd+alt+x")
        #expect(s.home.text("Documents/old/r.txt") == "the third" && s.has("Documents/old/r 2.txt") && s.has("Documents/old/r 3.txt"), "\(s.status)")
    }
    private func packed(_ tar: Data, in t: TestFolder) -> Data {
        t.data("packing", tar)
        runTool("/usr/bin/gzip", ["packing"], in: t.path)
        defer { t.remove("packing.gz") }
        return FileManager.default.contents(atPath: t.path + "/packing.gz")!
    }
    @Test func aLockedFileSaysSo() async {
        let t = home()
        runTool("/usr/bin/zip", ["-q", "-P", "geheim", "locked.zip", "plan.txt"], in: t.path + "/Documents")
        let s = await Stage.changing(t, config: "", at: "Documents/locked.zip", vim: false)
        #expect(s.rows == ["plan.txt"] && s.window.preview.preview?.note == "Password-protected.", "\(s.rows)")
        await s.press("cmd+alt+x")
        #expect(s.question == ["“locked.zip” is password-protected"])
        await s.press("g e h e i m return")
        #expect(s.home.text("Documents/plan 2.txt") == "plan", "\(s.status) \(s.question ?? [])")
    }

    @Test func whatIsNoArchiveSaysSoAndOneGetsOut() async {
        let s = await Stage.changing(at: "Downloads", vim: true)
        s.window.go(s.home.path + "/Downloads", item: "two.zip"); await s.settle()
        await s.press("return")
        #expect(s.window.message.content?.title == "“two.zip” can't be opened" && s.window.message.content?.text == "It is not an archive, or its format is not supported", "\(String(describing: s.window.message.content))")
        await s.press("h")
        #expect(s.folder == "/Downloads" && s.cursor == "two.zip")
        s.window.moveTo(s.rows.firstIndex(of: "one.jpg")!); await s.press("L")
        #expect(s.window.message.content?.title == "“one.jpg” can't be opened")
        s.window.go(s.home.path + "/Downloads"); await s.settle()
        s.window.go(s.home.path + "/Downloads/nowhere/x"); await s.settle()
        #expect(s.folder == "/Downloads" && s.status.hasPrefix("There is no folder"), "\(s.status)")
    }
    @Test func itChangesAndGoes() async {
        let s = await inside()
        var zip = MadeZip()
        zip.add("new.txt", "n")
        s.home.data("Documents/photos.zip", zip.bytes)
        s.pane.refresh(); await s.settle()
        #expect(await s.until { s.rows == ["new.txt"] }, "\(s.rows)")
        s.home.remove("Documents/photos.zip")
        s.pane.refresh(); await s.settle()
        #expect(await s.until { s.folder == "/Documents" }, "\(s.folder) \(s.status)")
    }
    /// What was read of an archive is let go with the last tab in it.
    @Test func nothingStaysInMemory() async {
        let s = await inside()
        #expect(s.app.looksIntoArchives)
        await s.press("cmd+t cmd+up")
        #expect(s.folder == "/Documents" && s.app.looksIntoArchives, "the first tab is still in it")
        await s.press("cmd+w")
        #expect(s.folder == "/Documents/photos.zip")
        await s.press("cmd+up")
        #expect(!s.app.looksIntoArchives)
        #expect(await s.until { Inside.keepsNothing })
    }
    @Test func theOtherSideTakesNothing() async {
        let s = await inside()
        s.window.run(.two_panes); await s.settle()
        s.window.go(s.home.path + "/Documents", item: "plan.txt"); await s.settle()
        s.window.run(.copy_to_other); await s.settle()
        #expect(s.status == "The other pane shows an archive. Files can't be added to it", "\(s.status)")
    }

    /// A name with a thousand folders in it, a name that is a file and a folder, and one that comes twice.
    @Test func strangeNames() async throws {
        let t = home()
        var tar = MadeTar()
        tar.add("a", "file"); tar.add("a/b", "in a file"); tar.add("twice", "1"); tar.add("twice", "2")
        tar.add(String(repeating: "d/", count: 4000) + "x", "deep"); tar.add("./", kind: "5"); tar.add("./dot/x", "1"); tar.add("..", kind: "5"); tar.add("", "none")
        t.data("odd.tar", tar.whole)
        let s = await Stage(t, vim: false)
        s.window.go(t.path + "/odd.tar"); await s.settle()
        #expect(s.rows.sorted() == ["a", "dot", "twice"], "\(s.rows) \(String(describing: s.window.message.content))")
        let listing = try Reading.read(t.path + "/odd.tar", Sort()).get().listing
        #expect(listing.archive == t.path + "/odd.tar")
        #expect(throws: ReadError.missing) { try Reading.read(t.path + "/odd.tar/a", Sort()).get() }
        #expect(throws: ReadError.stopped) { try Reading.read(t.data("other.tar", tar.whole), Sort()) { false }.get() }
    }
    @Test func sixtyThousandStayQuick() async throws {
        let t = TestFolder()
        var zip = MadeZip()
        for i in 0..<60_000 { zip.add("d\(i % 300)/file \(i).txt") }
        t.data("many.zip", zip.bytes)
        var began = DispatchTime.now()
        let top = try Reading.read(t.path + "/many.zip", Sort()).get().listing
        print("reading 60,000 names in an archive took \(seconds(since: began)) s")
        #expect(top.count == 300 && seconds(since: began) < 8)
        began = .now()
        #expect(try Reading.read(t.path + "/many.zip/d7", Sort()).get().listing.count == 200)
        #expect(seconds(since: began) < 0.2, "the second folder is there at once")
        Inside.forget()
    }
}

/// BROWSER_TEST_PICTURES=/some/folder swift test --filter InsidePictures
@MainActor @Suite(.enabled(if: ProcessInfo.processInfo.environment["BROWSER_TEST_PICTURES"] != nil)) struct InsidePictures {
    @Test(arguments: [true, false]) func all(dark: Bool) async {
        let t = TestFolder.ordinary(), end = dark ? "dark" : "light"
        var zip = MadeZip()
        for name in ["beach.jpg", "evening.jpg", "notes.md", "plan.pdf"] { zip.add(name, "# Holiday\n\nThree days at the sea.\n") }
        zip.add("Holiday/one.jpg", "1"); zip.add("Letters/two.txt", "2")
        t.data("Documents/photos.zip", zip.bytes); t.data("Documents/broken.zip", zip.bytes.prefix(60))
        let s = await Stage.changing(t, config: "", at: "Documents/photos.zip", dark: dark, vim: false)
        s.window.moveTo(4); await s.settle(); s.picture("inside-" + end)
        await s.press("cmd+a"); s.picture("inside-all-" + end)
        s.window.run(.view_columns); s.window.moveTo(0); await s.settle(); s.picture("inside-columns-" + end)
        s.window.run(.view_list); s.window.run(.two_panes); await s.settle(); s.picture("inside-two-" + end)
        s.window.run(.two_panes); s.window.go(t.path + "/Documents/broken.zip"); await s.settle(); s.picture("inside-broken-" + end)
        let small = await Stage(t, at: "Documents/photos.zip", size: NSSize(width: 480, height: 420), dark: dark, vim: false)
        small.picture("inside-small-" + end)
    }
}
