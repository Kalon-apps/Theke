import AppKit
import BrowserCore
import TestFolders
import Testing
@testable import Browser

@Suite(.serialized) @MainActor struct TwoFoldersTests {
    private let size = NSSize(width: 1200, height: 700)
    private func two(_ home: TestFolder = .ordinary(), changing: Bool = false, dark: Bool = true) async -> Stage {
        let s = changing ? await Stage.changing(home, at: "Downloads", size: size, dark: dark, vim: false)
            : await Stage(home, at: "Downloads", size: size, dark: dark, vim: false)
        await s.press("f3")
        return s
    }
    private func other(_ s: Stage) -> String { String((s.pane.beside?.folder ?? "-").dropFirst(s.home.path.count)) }

    @Test func f3OpensAndClosesAndTheOneInUseStays() async {
        let s = await two()
        #expect(s.window.otherArea != nil && other(s) == "/Downloads" && !s.pane.onRight && s.pane.beside!.onRight)
        #expect(s.window.list.scroll.frame.maxX < s.window.otherArea!.list.scroll.frame.minX)
        #expect(s.window.area.name.isInUse && !s.window.otherArea!.name.isInUse && s.window.area.name.title == "~/Downloads")
        #expect(s.window.list.isActive && !s.window.otherArea!.list.isActive && s.window.isOn(.two_panes))
        await s.press("tab cmd+up")
        #expect(s.folder == "" && s.pane.onRight && other(s) == "/Downloads")
        await s.press("f3")
        #expect(s.window.otherArea == nil && s.pane.beside == nil && s.folder == "" && !s.pane.onRight && s.window.area.name.isHidden)
        #expect(s.window.list.scroll.frame.width == s.window.header.frame.width && s.window.list.scroll.frame.minX == 0)
    }
    @Test func eachSideHasItsOwnFolderSelectionSortingAndHistory() async {
        let s = await two()
        await s.press("down down")
        let chosen = s.cursor
        await s.press("tab cmd+up")
        #expect(s.folder == "" && other(s) == "/Downloads")
        s.window.run(.sort_size)
        await s.press("cmd+alt+3")
        #expect(s.pane.view == .grid && s.pane.beside!.view == .list && s.pane.shown.sort.key == .size && s.pane.beside!.shown.sort.key == .name)
        await s.press("cmd+[")
        #expect(s.folder == "/Downloads")
        await s.press("tab tab")
        #expect(s.folder == "/Downloads" && !s.pane.onRight && s.cursor == chosen && s.pane.view == .list)
        await s.press("cmd+]")
        #expect(s.folder == "/Downloads", "the history of one side is not the other's")
    }
    @Test func tabGoesSidebarLeftRight() async {
        let s = await two()
        var places: [String] = []
        for _ in 0..<4 {
            await s.press("tab")
            places.append(s.window.isInSidebar ? "sidebar" : s.pane.onRight ? "right" : "left")
        }
        #expect(places == ["right", "sidebar", "left", "right"])
        places = []
        for _ in 0..<4 {
            await s.press("shift+tab")
            places.append(s.window.isInSidebar ? "sidebar" : s.pane.onRight ? "right" : "left")
        }
        #expect(places == ["left", "sidebar", "right", "left"])
    }
    @Test func aPressInTheOtherSideTakesTheKeysThere() async {
        let s = await two()
        let right = s.window.otherArea!.list
        s.window.rows(right, pressed: 1, [])
        #expect(s.pane.onRight && s.window.list === right && s.cursor == "three.jpg")
        await s.press("down")
        #expect(s.cursor == "two.zip")
    }
    @Test func theOtherSideFollowsTheDisk() async {
        let s = await two()
        await s.press("cmd+up")
        s.home.file("Downloads/new.txt")
        #expect(await s.until { s.pane.beside!.shown.count == 4 })
        #expect(s.window.otherArea!.list.model === s.pane.beside!.shown)
    }
    @Test func eachTabKeepsItsOwnTwo() async {
        let s = await two()
        await s.press("cmd+t")
        #expect(s.pane.beside == nil && s.window.otherArea == nil)
        await s.press("ctrl+shift+tab")
        #expect(s.pane.beside != nil && s.window.otherArea != nil)
        await s.press("cmd+w")
        #expect(s.window.panes.count == 1 && s.window.otherArea == nil)
    }
    @Test func copyAndMoveToTheOtherSide() async {
        let s = await two(changing: true)
        await s.press("tab")
        s.window.go(s.home.path + "/Empty"); await s.settle()
        await s.press("tab tab down")
        await s.press("f6")
        #expect(await s.until { s.has("Empty/three.jpg") && s.has("Downloads/three.jpg") })
        #expect(await s.until { s.pane.beside!.shown.count == 1 })
        await s.press("down shift+f6")
        #expect(await s.until { s.has("Empty/two.zip") && !s.has("Downloads/two.zip") })
        await s.press("cmd+z")
        #expect(await s.until { s.has("Downloads/two.zip") && !s.has("Empty/two.zip") })
    }
    @Test func nothingGoesOverWithoutASecondSide() async {
        let s = await Stage.changing(at: "Downloads", size: size, vim: false)
        await s.press("f6")
        #expect(s.status.contains("no other side"))
        await s.press("f3 f6")
        #expect(s.status.contains("same folder"))
    }
    @Test func aDropGoesIntoTheFolderOfThatSide() async {
        let s = await two(changing: true)
        await s.press("tab cmd+up tab tab")
        let right = s.window.otherArea!.list
        #expect(s.window.folder(in: right, at: nil) == s.home.path && s.window.folder(in: s.window.list, at: nil) == s.home.path + "/Downloads")
        let row = right.model.row(named: "Empty")!
        #expect(s.window.folder(in: right, at: row) == s.home.path + "/Empty")
    }
    @Test func aNarrowWindowSaysSoAndShowsOnlyTheSideInUse() async {
        let small = await Stage(.ordinary(), at: "Downloads", size: NSSize(width: 480, height: 500), vim: false)
        await small.press("f3")
        #expect(small.pane.beside == nil && small.status.contains("too narrow"))
        let s = await two()
        s.window.window.setContentSize(NSSize(width: 480, height: 500))
        s.window.layout()
        #expect(s.pane.beside != nil && s.window.otherArea == nil && s.window.area.name.isHidden)
        s.window.window.setContentSize(size)
        s.window.layout()
        #expect(s.window.otherArea != nil && s.window.otherArea!.list.model === s.pane.beside!.shown)
    }
    @Test func ejectingADiskLeavesItOnBothSides() async {
        let s = await two()
        await s.press("cmd+up")
        s.window.eject(s.home.path + "/Downloads", "Stick"); await s.settle()
        #expect(s.folder == "" && other(s) == "")
    }
    @Test func aFolderOfTheOtherSideSpringsOpenThereAndOneGetsBack() async {
        let s = await two(changing: true)
        s.outside.springDelay = 0.15
        await s.press("tab cmd+up tab tab")
        s.haveBeen(in: "Documents")
        let right = s.window.otherArea!.list, row = right.rect(right.model.row(named: "Documents")!)
        let drag = FakeDrag([s.home.path + "/Downloads/one.jpg"]).at(NSPoint(x: row.midX, y: row.midY), in: right)
        #expect(right.draggingUpdated(drag) != [])
        #expect(await s.until { other(s) == "/Documents" })
        #expect(s.folder == "/Downloads", "the side that is dragged from stays")
        s.outside.buttonIsDown = false
        #expect(await s.until { other(s) == "" })
        #expect(s.folder == "/Downloads" && s.has("Downloads/one.jpg"))
        // Dropped in the folder that sprang open, it is copied or moved there, and the side stays.
        s.outside.buttonIsDown = true
        await s.settle()
        #expect(right.draggingUpdated(drag.at(NSPoint(x: row.midX, y: row.midY), in: right)) != [])
        #expect(await s.until { other(s) == "/Documents" })
        await s.settle()
        #expect(right.draggingUpdated(drag.at(NSPoint(x: 100, y: 400), in: right)) != [] && right.performDragOperation(drag))
        s.outside.buttonIsDown = false
        #expect(await s.until { s.has("Documents/one.jpg") })
        try? await Task.sleep(for: .milliseconds(600))
        #expect(other(s) == "/Documents" && s.folder == "/Downloads")
    }
    @Test func aNameIsChangedOnTheSideInUse() async throws {
        let s = await two(changing: true)
        await s.press("tab down f2")
        let field = try #require(s.window.renaming?.field)
        #expect(s.pane.onRight && field.isDescendant(of: s.window.list.scroll))
        await s.press("zz return")
        #expect(s.has("Downloads/zz.jpg") && !s.has("Downloads/three.jpg"))
        #expect(await s.until { s.pane.beside!.shown.row(named: "zz.jpg") != nil })
        await s.press("f2")
        s.window.rows(s.window.otherArea!.list, pressed: 0, [])
        #expect(s.window.renaming == nil && !s.pane.onRight)
    }
    @Test(arguments: [0, 24]) func thePreviewMayStandAtTheLeft(spacing: Int) async {
        for dark in [true, false] {
            let config = "[preview]\nside = \"left\"\n[look]\nspacing = \(spacing)\n"
            let s = await Stage(.ordinary(), config: config, at: "Downloads", size: size, dark: dark, vim: false)
            await s.press("f3 tab cmd+up down")
            let left = s.window.otherArea!.list.scroll.frame, right = s.window.list.scroll.frame
            #expect(s.pane.onRight && s.window.preview.frame.minX == 0 && s.window.preview.frame.maxX <= left.minX)
            #expect(left.maxX < right.minX && right.maxX <= s.window.card.bounds.maxX && abs(left.width - right.width) <= 1)
            #expect(s.window.card.frame.maxX == size.width - CGFloat(spacing))
            s.picture("two-preview-left-\(spacing)-\(dark ? "dark" : "light")")
        }
    }
    @Test func picturesOfTheTwo() async {
        for dark in [true, false] {
            let s = await two(changing: true, dark: dark)
            await s.press("tab cmd+up tab tab down")
            s.picture("two-\(dark ? "dark" : "light")")
            await s.press("tab cmd+alt+3")
            s.picture("two-grid-\(dark ? "dark" : "light")")
            let narrow = await Stage(.ordinary(), at: "Downloads", size: NSSize(width: 760, height: 500), dark: dark, vim: false)
            await narrow.press("f3 tab cmd+alt+2")
            narrow.picture("two-narrow-\(dark ? "dark" : "light")")
        }
    }
}
