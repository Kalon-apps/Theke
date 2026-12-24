import AppKit
import BrowserCore
import TestFolders
import Testing
@testable import Browser

@Suite(.serialized) @MainActor struct MeasuringTests {
    private func folders() -> TestFolder {
        let t = TestFolder.ordinary()
        for (name, size) in [("little", 10), ("large", 3_000_000), ("middle", 40_000)] { t.file("Empty/\(name)/below/file", String(repeating: "a", count: size)) }
        t.file("Empty/plain.txt", "1234567")
        return t
    }
    private func sizes(_ s: Stage) -> [String] {
        let list = s.window.list
        return list.model.rows.indices.map { list.model.name($0) + " " + list.value(.size, $0, list.model.entry($0)) }
    }

    @Test(arguments: [true, false]) func allFoldersOfTheList(dark: Bool) async {
        let s = await Stage(folders(), at: "Empty", dark: dark, vim: false)
        s.window.run(.sort_size)
        #expect(sizes(s) == ["large –", "little –", "middle –", "plain.txt 7 bytes"])
        s.window.run(.folder_sizes)
        #expect(s.status.hasPrefix("Measuring the folders"))
        await s.settle()
        #expect(sizes(s) == ["large 3 MB", "middle 40 KB", "little 10 bytes", "plain.txt 7 bytes"], "\(sizes(s))")
        #expect(s.status == "Measured 3 folders, 3 MB" && s.selected == ["large"])
        s.picture("sizes-" + (dark ? "dark" : "light"))
        // Asked to read again, it forgets them.
        s.window.run(.refresh); await s.settle()
        #expect(sizes(s) == ["large –", "little –", "middle –", "plain.txt 7 bytes"])
    }
    @Test func onlyTheSelectedOnes() async {
        let s = await Stage(folders(), at: "Empty")
        await s.press("v j z s")
        #expect(sizes(s) == ["large 3 MB", "little 10 bytes", "middle –", "plain.txt 7 bytes"], "\(sizes(s))")
    }
    @Test func escStops() async {
        let s = await Stage(folders(), at: "Empty")
        s.window.run(.folder_sizes)
        s.window.run(.clear)
        #expect(s.pane.measuring == nil && s.status.hasPrefix("Stopped"))
        await s.settle()
        #expect(sizes(s).filter { $0.hasSuffix("–") }.count == 3)
        // Going elsewhere stops it as well.
        s.window.run(.folder_sizes)
        s.pane.goUp(); await s.settle()
        #expect(s.pane.measuring == nil && !s.status.hasPrefix("Measur"))
    }
    /// macOS would ask about these, and the user has not been there yet.
    @Test func placesNobodyHasGoneToAreLeftOut() async {
        let s = await Stage(folders(), vim: false)
        s.window.run(.folder_sizes); await s.settle()
        #expect(sizes(s).contains("Documents –") && sizes(s).contains("Empty 3 MB") && s.status.contains("could not be looked into"), "\(sizes(s)) \(s.status)")
    }
    @Test func aListWithoutFolders() async {
        let s = await Stage(.ordinary(), at: "Downloads")
        await s.press("z s")
        #expect(s.status == "There are no folders here to measure")
    }
}
