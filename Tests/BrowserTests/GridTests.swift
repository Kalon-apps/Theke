import AppKit
import BrowserCore
import TestFolders
import Testing
@testable import Browser

/// Makes no pictures; it notes which were asked for and stopped.
final class Asked: @unchecked Sendable {
    private let lock = NSLock()
    private var all: [String] = [], stopped: [String] = []
    var isSlow = false
    var names: [String] { lock.lock(); defer { lock.unlock() }; return all }
    var stops: [String] { lock.lock(); defer { lock.unlock() }; return stopped }
    var maker: Thumbnails.Maker {
        { [self] want, done in
            lock.lock(); all.append(Paths.name(want.path)); lock.unlock()
            if !isSlow { done(Asked.picture(Int(want.side) * 2)) }
            return { [self] in lock.lock(); stopped.append(Paths.name(want.path)); lock.unlock() }
        }
    }
    static func picture(_ side: Int, _ colour: CGColor = CGColor(srgbRed: 0.3, green: 0.5, blue: 0.7, alpha: 1)) -> CGImage {
        let c = CGContext(data: nil, width: side, height: side * 3 / 4, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        c.setFillColor(colour)
        c.fill(CGRect(x: 0, y: 0, width: c.width, height: c.height))
        return c.makeImage()!
    }
}

extension TestFolder {
    /// Numbered files in one folder, "many".
    static func many(_ count: Int, ending: String = "txt") -> TestFolder {
        let t = TestFolder()
        for i in 0..<count { t.file("many/\(1000 + i).\(ending)") }
        return t
    }
}

@Suite(.serialized) @MainActor struct GridTests {
    private func grid(_ home: TestFolder = .many(40), config: String = "", size: NSSize = NSSize(width: 1000, height: 640), dark: Bool = true, vim: Bool = false) async -> Stage {
        let s = await Stage(home, config: "[list]\nview = \"grid\"\n" + config, at: "many", size: size, dark: dark, vim: vim)
        return s
    }
    private func row(_ s: Stage) -> Int { s.pane.shown.cursor ?? -1 }

    @Test func theViewIsChosenByKeyAndButtonAndKept() async {
        let s = await Stage(.many(5), at: "many", vim: false)
        #expect(s.window.grid == nil, "nothing is made before it is used")
        await s.press("cmd+alt+3")
        #expect(s.pane.view == .grid && s.window.active === s.window.grid && s.window.list.scroll.isHidden && s.window.columns.isHidden && s.window.header.isHidden)
        #expect(s.app.settings.view == .grid && s.window.grid?.model === s.pane.shown)
        #expect(s.window.top.zones.contains { $0.name == "Grid" && $0.isOn })
        await s.press("cmd+alt+1")
        #expect(s.pane.view == .list && s.window.grid == nil && !s.window.list.scroll.isHidden)
    }
    @Test func arrowsGoInBothDirections() async {
        let s = await grid()
        let across = s.window.grid!.across
        #expect(across > 2 && s.window.grid!.rect(1).minX > s.window.grid!.rect(0).minX && s.window.grid!.rect(across).minY > s.window.grid!.rect(0).minY)
        await s.press("right right")
        #expect(row(s) == 2 && s.folder == "/many")
        await s.press("down")
        #expect(row(s) == across + 2)
        await s.press("left up")
        #expect(row(s) == 1 && s.selected == ["1001.txt"])
        await s.press("end")
        #expect(row(s) == 39)
        await s.press("up down")
        #expect(row(s) == 39, "the last line is short; its last item stands below what is further right")
        await s.press("cmd+up")
        #expect(s.folder == "" && s.cursor == "many", "Cmd+Up still goes to the folder above")
    }
    @Test func shiftWithArrowsSelects() async {
        let s = await grid()
        let across = s.window.grid!.across
        await s.press("shift+right shift+right")
        #expect(s.selected.count == 3)
        await s.press("shift+down")
        #expect(s.selected.count == across + 3)
    }
    @Test func theLettersOfVimMoveToo() async {
        let s = await grid(vim: true)
        await s.press("l l j h")
        #expect(row(s) == s.window.grid!.across + 1)
    }
    @Test func typingFindsAndArrowsStillGoSideways() async {
        let s = await grid()
        await s.press("102 right")
        #expect(s.rows.count == 10 && s.cursor == "1021.txt" && s.folder == "/many")
    }
    @Test func theMouseTakesItemsAndAreas() async {
        let s = await grid()
        let grid = s.window.grid!
        let first = grid.rect(0), second = grid.rect(1)
        #expect(grid.row(at: CGPoint(x: second.midX, y: second.midY)) == 1)
        #expect(grid.row(at: CGPoint(x: second.minX + 1, y: second.midY)) == nil, "between two items there is free space")
        // An area over the second and third item of the first two lines.
        s.window.rows(grid, dragged: IndexSet([1, 2, grid.across + 1, grid.across + 2]))
        #expect(s.selected == ["1001.txt", "1002.txt", "\(1001 + grid.across).txt", "\(1002 + grid.across).txt"])
        drag(grid, from: CGPoint(x: first.minX + 1, y: first.minY + 1), to: CGPoint(x: second.midX, y: second.midY))
        #expect(s.selected == ["1000.txt", "1001.txt"])
    }
    private func drag(_ view: RowsView, from: CGPoint, to: CGPoint) {
        func event(_ type: NSEvent.EventType, _ point: CGPoint) -> NSEvent {
            NSEvent.mouseEvent(with: type, location: view.convert(point, to: nil), modifierFlags: [], timestamp: 0, windowNumber: view.window!.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
        }
        view.mouseDown(with: event(.leftMouseDown, from))
        view.mouseDragged(with: event(.leftMouseDragged, to))
        view.mouseUp(with: event(.leftMouseUp, to))
    }
    @Test func aNameIsChangedInItsPlace() async {
        let s = await Stage.changing(.many(9), config: "[list]\nview = \"grid\"", at: "many", vim: false)
        await s.press("right cmd+r")
        let field = s.window.renaming!.field
        #expect(field.superview === s.window.grid)
        #expect(s.window.grid!.rect(1).contains(field.frame))
        field.text.stringValue = "new.txt"
        field.finish()
        #expect(await s.until { s.has("many/new.txt") })
    }
    @Test func aDropOnAFolderGoesIntoIt() async {
        let home = TestFolder.many(3)
        home.folder("many/inside")
        let s = await Stage.changing(home, config: "[list]\nview = \"grid\"", at: "many", vim: false)
        let grid = s.window.grid!
        #expect(s.window.folder(in: grid, at: 0) == s.home.path + "/many/inside" && s.window.folder(in: grid, at: nil) == s.home.path + "/many")
    }
    @Test func biggerAndSmallerChangeThePictures() async {
        let s = await grid()
        let across = s.window.grid!.across
        await s.press("cmd+= cmd+=")
        #expect(s.app.settings.gridSize == 128 && s.window.grid!.across < across && s.app.settings.fontSize == 13)
        await s.press("cmd+-")
        #expect(s.app.settings.gridSize == 96)
        await s.press("cmd+0")
        #expect(s.app.settings.gridSize == 72 && s.window.grid!.across == across)
    }
    @Test func inTheListTheyChangeTheText() async {
        let s = await Stage(.many(100), at: "many", vim: false)
        await s.press("cmd++ cmd++")
        #expect(s.app.settings.fontSize == 15 && s.app.look.lines.font(.normal).pointSize == 15 && s.app.settings.gridSize == 72)
        for _ in 0..<20 { await s.press("cmd++") }
        #expect(s.app.settings.fontSize == 24 && s.window.list.rowHeight >= 32, "rows grow with large text")
        await s.press("cmd+0")
        #expect(s.app.settings.fontSize == 13 && s.window.list.rowHeight == 32)
    }
    @Test func picturesAreAskedOnlyForWhatIsOnTheScreen() async {
        let asked = Asked()
        let s = await grid(.many(400, ending: "jpg"))
        let grid = s.window.grid!
        grid.thumbnails!.make = asked.maker
        grid.thumbnails!.close()
        grid.needsDisplay = true
        s.picture("unused-grid")
        await s.settle()
        let first = asked.names.count
        #expect(first > 0 && first == grid.visibleRows.count && first < 80, "\(first)")
        await s.press("end")
        s.picture("unused-grid-end")
        await s.settle()
        #expect(asked.names.count > first && asked.names.count < 3 * first && asked.names.contains("1399.jpg") && !asked.names.contains("1200.jpg"))
    }
    @Test func whatIsScrolledAwayIsStopped() async {
        let asked = Asked()
        asked.isSlow = true
        let s = await grid(.many(400, ending: "jpg"))
        let grid = s.window.grid!
        grid.thumbnails!.close()
        grid.thumbnails!.make = asked.maker
        grid.thumbnails!.moved()
        #expect(await s.until { asked.names.count == 4 }, "four at a time")
        grid.scrollTo(3000)
        #expect(await s.until { asked.stops.count == 4 && asked.names.count == 8 })
        grid.hidePictures()
        #expect(asked.stops.count == 8)
        // Other tests that run beside this one count too.
        #expect(await s.until { Work.open == 0 })
    }
    @Test func nothingIsAskedWhileItFliesPast() async {
        let asked = Asked()
        let s = await grid(.many(400, ending: "jpg"))
        let grid = s.window.grid!
        grid.thumbnails!.close()
        grid.thumbnails!.make = asked.maker
        for i in 1...10 {
            grid.scrollTo(CGFloat(i) * 500)
            try? await Task.sleep(for: .milliseconds(20))
        }
        #expect(asked.names.isEmpty)
        await s.settle()
        #expect(!asked.names.isEmpty && asked.names.count == grid.visibleRows.count)
    }
    @Test func picturesStayWithinTheirLimit() async {
        let s = await grid(.many(400, ending: "jpg"))
        let thumbnails = s.window.grid!.thumbnails!
        thumbnails.close()
        thumbnails.make = Asked().maker
        thumbnails.limit = 3 * 1024 * 1024
        for i in 0..<8 {
            s.window.grid!.scrollTo(CGFloat(i) * 700)
            await s.settle()
        }
        #expect(thumbnails.bytes > 0 && thumbnails.bytes <= thumbnails.limit)
        await s.press("cmd+alt+1")
        #expect(thumbnails.bytes == 0, "leaving the view lets them go")
    }
    @Test func onlyImagesFilmsAndPDFsHavePictures() async {
        let home = TestFolder()
        for name in ["a.jpg", "b.mov", "c.pdf", "d.txt", "e.zip"] { home.file("many/\(name)") }
        home.folder("many/f.jpg")
        home.link("many/g.jpg", to: home.path + "/many/a.jpg")
        let asked = Asked()
        let s = await grid(home)
        s.window.grid!.thumbnails!.close()
        s.window.grid!.thumbnails!.make = asked.maker
        s.window.grid!.thumbnails!.moved()
        await s.settle()
        #expect(asked.names.sorted() == ["a.jpg", "b.mov", "c.pdf"])
    }
    @Test func theListShowsPicturesOnlyIfAsked() async {
        let s = await Stage(.many(3, ending: "jpg"), at: "many")
        #expect(s.window.list.thumbnails == nil)
        let other = await Stage(.many(3, ending: "jpg"), config: "[list]\npictures = true", at: "many")
        #expect(other.window.list.thumbnails != nil)
    }
    @Test func longNamesTakeTwoLinesAndKeepTheirEnd() async {
        let s = await Stage(.many(1))
        let lines = s.app.look.lines
        let style = TextLines.Style(font: .normal, role: .text)
        #expect(lines.wrapped("short.txt", style, width: 100, cutMiddle: true).count == 1)
        let two = lines.wrapped("Screenshot 2026-12-01 at 19.34.55 of the whole window final.png", style, width: 100, cutMiddle: true)
        #expect(two.count == 2 && two.allSatisfy { $0.width <= 100.5 })
        #expect(CTLineGetGlyphCount(two[1].line) > 5)
    }
    @Test func aRealPictureArrives() async throws {
        let home = TestFolder()
        home.folder("many")
        let png = try #require(NSBitmapImageRep(cgImage: Asked.picture(200)).representation(using: .png, properties: [:]))
        try png.write(to: URL(fileURLWithPath: home.path + "/many/real.png"))
        let s = await grid(home)
        s.window.grid!.thumbnails!.moved()
        #expect(await s.until { s.window.grid!.thumbnails!.bytes > 0 })
    }
    @Test func picturesOfTheWindow() async {
        for dark in [true, false] {
            let home = TestFolder()
            for name in ["Holiday", "Projects", "Music"] { home.folder("many/\(name)") }
            for (i, name) in ["beach.jpg", "Screenshot 2026-12-01 at 19.34.55 of the whole window.png", "notes.txt", "report-final-version-signed-by-everybody.pdf", "clip.mov", "data.csv", "archive.zip", "main.swift",
                              "IMG_2044.jpg", "IMG_2045.jpg", "a-very-long-name-without-any-space-at-all-2026.jpg", "Überblick über das ganze Jahr.docx"].enumerated() { home.file("many/\(name)", String(repeating: "x", count: i * 900)) }
            let s = await Stage(home, config: "[list]\nview = \"grid\"", at: "many", dark: dark, vim: false)
            let colours = [CGColor(srgbRed: 0.25, green: 0.55, blue: 0.75, alpha: 1), CGColor(srgbRed: 0.8, green: 0.5, blue: 0.3, alpha: 1), CGColor(srgbRed: 0.35, green: 0.6, blue: 0.4, alpha: 1)]
            s.window.grid!.thumbnails!.close()
            s.window.grid!.thumbnails!.make = { want, done in done(Asked.picture(144, colours[Paths.name(want.path).count % 3])); return {} }
            s.window.grid!.needsDisplay = true
            s.picture("grid-before-\(dark ? "dark" : "light")")
            await s.settle()
            await s.press("right right right right shift+right")
            s.picture("grid-\(dark ? "dark" : "light")")
        }
    }
}

@Suite(.serialized) @MainActor struct GroupViewTests {
    private func mixed() -> TestFolder {
        let home = TestFolder()
        for name in ["Holiday", "Projects"] { home.folder("many/\(name)") }
        for name in ["a.txt", "b.jpg", "c.txt", "d.jpg", "e.jpg", "f.pdf", "g.zip"] { home.file("many/\(name)") }
        return home
    }

    @Test func chosenByCommandKeptAndOffInColumns() async {
        let s = await Stage(mixed(), at: "many")
        await s.press(", K")
        #expect(s.app.settings.group == .kind && s.pane.shown.headings.map(\.title) == ["Folders", "Archives", "PDFs", "Pictures", "Texts"])
        #expect(s.rows == ["Holiday", "Projects", "g.zip", "f.pdf", "b.jpg", "d.jpg", "e.jpg", "a.txt", "c.txt"])
        await s.press("z c")
        #expect(s.pane.shown.headings.isEmpty && s.rows.first == "Holiday" && s.rows.last == "g.zip")
        await s.press("z l")
        #expect(!s.pane.shown.headings.isEmpty)
        await s.press(", N")
        #expect(s.pane.shown.headings.isEmpty && s.app.settings.group == Grouping.none)
    }
    @Test func aNewFolderAndASearchHaveThemToo() async {
        let home = mixed()
        home.file("many/Holiday/x.jpg")
        let s = await Stage(home, config: "[list]\ngroup = \"kind\"", at: "many")
        await s.press("return")
        #expect(s.folder == "/many/Holiday" && s.pane.shown.headings.map(\.title) == ["Pictures"])
        await s.press("h F jpg")
        #expect(s.pane.found?.headings.map(\.title) == ["Pictures"])
    }
    @Test func keysGoOverHeadings() async {
        let s = await Stage(mixed(), config: "[list]\ngroup = \"kind\"", at: "many")
        let list = s.window.list
        #expect(list.rect(2).minY - list.rect(1).maxY > 20 && list.row(at: CGPoint(x: 100, y: list.rect(2).minY - 5)) == nil)
        await s.press("j j j")
        #expect(s.cursor == "f.pdf")
        await s.press("z g")
        let grid = s.window.grid!
        #expect(grid.rect(2).minX == grid.rect(0).minX && grid.rect(2).minY > grid.rect(0).maxY, "each group begins a line")
        await s.press("g g j")
        #expect(s.cursor == "g.zip")
        await s.press("j j l")
        #expect(s.cursor == "d.jpg")
    }
    @Test func picturesOfTheGroups() async {
        for dark in [true, false] {
            let s = await Stage(mixed(), config: "[list]\ngroup = \"kind\"", at: "many", dark: dark)
            await s.press("j j j J")
            s.picture("groups-list-\(dark ? "dark" : "light")")
            await s.press("z g")
            s.picture("groups-grid-\(dark ? "dark" : "light")")
        }
    }
}
