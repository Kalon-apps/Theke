import AppKit
import TestFolders
import Testing
@testable import Browser

/// What is closed leaves the memory: the lists with their files, and all that belongs to a window. macOS may keep the empty window itself for a while.
@Suite(.serialized) @MainActor struct LeavingTests {
    @Test func aClosedWindowGoesAway() async {
        let t = TestFolder.ordinary(), s = await Stage(t, vim: false)
        weak var window: BrowserController?, list: RowsView?, side: RowsView?, grid: RowsView?, column: RowsView?, places: SidebarView?
        autoreleasepool {
            let other = s.app.openWindow([t.path + "/Downloads"])
            (window, list, places) = (other, other.list, other.sidebar)
        }
        await s.settle()
        autoreleasepool { window?.run(.two_panes); side = window?.otherArea?.list }
        await s.settle()
        autoreleasepool { window?.run(.view_grid); grid = window?.grid }
        await s.settle()
        #expect(side != nil && grid != nil)
        autoreleasepool { window?.run(.view_columns); column = window?.columns.shownRows.first }
        await s.settle()
        #expect(await s.until { grid == nil } && column != nil, "the grid goes when another view is shown")
        autoreleasepool { window?.window.close() }
        await s.settle()
        #expect(await s.until { window == nil && list == nil && side == nil && column == nil && places == nil },
                "\([window == nil, list == nil, side == nil, column == nil, places == nil])")
    }
}
