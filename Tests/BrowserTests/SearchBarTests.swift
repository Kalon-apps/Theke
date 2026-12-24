import AppKit
import BrowserCore
import TestFolders
import Testing
@testable import Browser

/// The search with conditions, and the bar above the finds.
@MainActor @Suite(.serialized) struct SearchBarTests {
    private func stage(size: NSSize = NSSize(width: 1000, height: 640), dark: Bool = true) async -> Stage {
        let home = TestFolder.ordinary()
        home.file("Documents/Notes/invoice.txt", "The Invoice of May"); home.file("Documents/Notes/invoice.pdf", "%PDF")
        return await Stage(home, at: "Documents", size: size, dark: dark, vim: false)
    }
    private func bar(_ s: Stage) -> SearchBar? { s.window.area.searchBar }
    private func press(_ s: Stage, _ chip: String) async { bar(s)?.zones.first { $0.name == chip }?.action(); await s.settle() }

    @Test func itComesAndGoes() async {
        let s = await stage()
        #expect(bar(s) == nil)
        await s.press("cmd+shift+f")
        #expect(bar(s)?.zones.map(\.name) == ["Names", "Inside texts", "Any kind", "Any date", "Any size"])
        await s.press("i n v")
        #expect(s.rows == ["invoice.pdf", "invoice.txt"] || s.rows == ["invoice.txt", "invoice.pdf"], "\(s.rows)")
        #expect(bar(s)!.frame.maxY <= s.window.area.header.frame.minY || bar(s)!.frame.maxY <= s.window.list.scroll.frame.minY)
        await s.press("escape")
        #expect(bar(s) == nil && s.pane.finding == nil)
        await s.press("cmd+f p")
        #expect(bar(s) == nil, "not for the filter")
    }
    @Test func insideTexts() async {
        let s = await stage()
        await s.press("cmd+shift+f i n v o i c e")
        await press(s, "Inside texts")
        #expect(s.window.top.typed == "in:invoice" && s.rows == ["invoice.txt"], "\(s.window.top.typed) \(s.rows)")
        #expect(bar(s)?.zones.first { $0.name == "Inside texts" }?.isOn == true)
        s.picture("search-inside-dark")
        await press(s, "Names")
        #expect(s.window.top.typed == "invoice" && s.rows.count == 2)
    }
    @Test func aKindFromTheMenu() async throws {
        let s = await stage(dark: false)
        await s.press("cmd+shift+f i n v")
        await press(s, "Any kind")
        #expect(s.outside.notes.last?.hasPrefix("menu Any kind,") == true)
        let line = try #require(bar(s)?.menu(0).items.first { $0.title == "Documents" })
        _ = line.target?.perform(line.action, with: line); await s.settle()
        #expect(s.window.top.typed == "inv kind:document" && s.rows.count == 2 && bar(s)!.zones.contains { $0.name == "Documents" && $0.isOn })
        s.picture("search-kind-light")
    }
    /// Words for the inside of files make a search of the filter.
    @Test func typedInTheFilter() async {
        let s = await stage()
        await s.press("cmd+f"); s.window.typed(.find, "in:may"); await s.settle()
        #expect(s.pane.finding?.kind == .search && s.rows == ["invoice.txt"] && bar(s) != nil)
    }
    @Test func narrow() async {
        let s = await stage(size: NSSize(width: 460, height: 320))
        await s.press("cmd+shift+f i n")
        s.picture("search-narrow")
        #expect(bar(s)!.zones.count >= 3 && bar(s)!.zones.allSatisfy { $0.rect.maxX <= bar(s)!.bounds.width })
    }
}
