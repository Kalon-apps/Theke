import AppKit
import BrowserCore
import TestFolders
import Testing
@testable import Browser

@Suite(.serialized) @MainActor struct RecentPlacesTests {
    private func titles(_ s: Stage) -> [String] { s.window.palette?.found.map(\.title) ?? [] }

    /// Home, then Documents, then Downloads.
    private func wandered(_ config: String = "") async -> Stage {
        let s = await Stage(.ordinary(), config: config.isEmpty ? nil : config, vim: false)
        for folder in ["Documents", "Downloads"] { s.window.go(s.home.path + "/" + folder); await s.settle() }
        return s
    }

    @Test func theLatestComeFirstAndReturnGoesThere() async {
        let s = await wandered()
        await s.press("cmd+ctrl+r")
        #expect(titles(s).prefix(2) == ["Documents", "Home"], "the folder one is in is not offered")
        #expect(titles(s).last == "Forget all recent places")
        await s.press("return")
        #expect(s.window.palette == nil && s.folder == "/Documents")
        await s.press("cmd+ctrl+r cmd+ctrl+r")
        #expect(s.window.palette == nil, "the same key closes it")
    }
    @Test func typingNarrowsAndCmdReturnOpensATab() async {
        let s = await wandered()
        await s.press("cmd+ctrl+r"); await s.press("docu")
        #expect(titles(s) == ["Documents"])
        await s.press("cmd+return")
        #expect(s.window.panes.count == 2 && s.folder == "/Documents" && s.window.palette == nil)
    }
    @Test func pinsAndDisksAreThereToo() async {
        let home = TestFolder.ordinary()
        home.file(".config/\(Product.command)/pins.txt", "~/Empty | Nothing here\n~/Documents\n")
        let s = await Stage(home, vim: false)
        s.window.go(s.home.path + "/Documents"); await s.settle()
        s.app.show([Disk(name: "Backup", path: s.home.path + "/Empty/disk", free: 1, total: 2, canEject: true)])
        await s.press("cmd+ctrl+r")
        #expect(titles(s) == ["Home", "Nothing here", "Backup", "Forget all recent places"], "each place once")
    }
    @Test func theyAreKeptAndCanBeForgotten() async {
        let s = await wandered()
        #expect(s.app.recent == ["Downloads", "Documents", ""].map { $0.isEmpty ? s.home.path : s.home.path + "/" + $0 })
        #expect(await s.until { OwnFiles(s.app.surroundings).read(.state).map { Remembered.load($0).recent == s.app.recent } == true }, "in the state file")
        await s.press("cmd+ctrl+r"); await s.press("forget"); await s.press("return")
        #expect(s.app.recent.isEmpty && s.folder == "/Downloads" && s.status.contains("empty now"))
        await s.press("cmd+ctrl+r")
        #expect(!titles(s).contains("Documents") && !titles(s).contains("Forget all recent places"))
    }
    @Test func offKeepsNothingAndForgets() async {
        let s = await wandered()
        #expect(!s.app.recent.isEmpty)
        s.home.file(".config/\(Product.command)/config.toml", "[general]\nrecent_places = false\n")
        s.app.filesChanged()
        await s.settle()
        s.window.go(s.home.path + "/Empty"); await s.settle()
        #expect(s.app.recent.isEmpty)
        s.home.file(".config/\(Product.command)/config.toml", "")
        s.app.filesChanged()
        #expect(!s.app.recent.contains(s.home.path + "/Documents"), "what was forgotten does not come back")
    }
    @Test func atMostFiftyAndNoneTwice() {
        var remembered = Remembered()
        for i in 0..<60 { remembered.visit("/f\(i % 55)") }
        #expect(remembered.recent?.count == 50 && remembered.recent?.first == "/f4" && Set(remembered.recent!).count == 50)
    }
    @Test func picturesOfTheList() async {
        for dark in [true, false] {
            let home = TestFolder.ordinary()
            home.file(".config/\(Product.command)/pins.txt", "~/Empty | A pinned one with a rather long name that has to be cut somewhere\n")
            let s = await Stage(home, dark: dark, vim: false)
            for folder in ["Documents/Notes", "Downloads", "Documents"] { s.window.go(s.home.path + "/" + folder); await s.settle() }
            await s.press("cmd+ctrl+r")
            s.picture("places-\(dark ? "dark" : "light")")
        }
    }
}
