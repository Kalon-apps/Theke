import AppKit
import Testing
import TestFolders
@testable import Browser
@testable import BrowserCore

@Suite(.serialized) @MainActor struct SettingsColoursTests {
    private static func palette(_ accent: String) -> String {
        ##"{"dark": {"surface": "#0f1115", "on_surface": "#e8eaf0", "primary": "\##(accent)"}, "light": {"surface": "#fafaff", "on_surface": "#15161c", "primary": "#4455aa"}}"##
    }
    private static func withKalon(_ theme: String = "", accent: String = "#aabbff") -> TestFolder {
        let t = TestFolder.ordinary()
        t.file(".config/kalon/kalon.toml", "[theme]\n\(theme)\n")
        t.file("Library/Caches/Kalon/wallpaper-colors.json", palette(accent))
        return t
    }
    private func accent(_ s: Stage) -> String { s.app.look.palette[.accent].hex }

    @Test func kalonsColoursAreWornAndFollowed() async {
        let s = await Stage(SettingsColoursTests.withKalon(), vim: false)
        #expect(accent(s) == "#aabbff" && s.window.root.color == s.app.look.color(.window))
        s.app.watchFiles()
        try? await Task.sleep(for: .milliseconds(300))
        s.home.file("Library/Caches/Kalon/wallpaper-colors.json", SettingsColoursTests.palette("#ffaa00"))
        #expect(await s.until { accent(s) == "#ffaa00" })
        s.home.file(".config/kalon/kalon.toml", "[theme]\nmode = \"light\"\n")
        #expect(await s.until { accent(s) == "#4455aa" }, "its light or dark counts, too")
        s.home.file(".config/kalon/kalon.toml", "[theme]\nmode = \"dark\"\neink = true\n")
        #expect(await s.until { accent(s) == RGBA(hex: "#ffaa00")!.ink.hex })
        // While Kalon writes its file nothing blinks.
        s.home.file(".config/kalon/kalon.toml", "[theme]\nmode = ")
        s.app.filesChanged()
        #expect(accent(s) == RGBA(hex: "#ffaa00")!.ink.hex)
    }
    @Test func withoutKalonOursAreWorn() async {
        let s = await Stage(.ordinary(), vim: false)
        #expect(s.app.look.palette == .dark)
        s.openSettings("colours")
        let names = s.settings.list.parts(of: "look.palette").map(\.part.name)
        #expect(names.first == "Palette Theke" && !names.contains("Palette Like Kalon") && names.count == 11)
    }
    @Test func aPaletteIsChosen() async {
        let s = await Stage(SettingsColoursTests.withKalon(), config: "", vim: false)
        s.home.file(".config/\(Product.command)/palettes/Mine.json", SettingsColoursTests.palette("#00ff88"))
        s.openSettings("colours")
        s.pressPart("look.palette", "Nord")
        #expect(accent(s) == "#8fbcbb" && s.config?.contains("palette = \"nord\"") == true)
        s.pressPart("look.palette", "Theke")
        #expect(s.app.look.palette == .dark)
        s.pressPart("look.palette", "Mine")
        #expect(accent(s) == "#00ff88")
        s.pressPart("look.palette", "Like Kalon")
        #expect(accent(s) == "#aabbff" && s.config?.contains("palette") == false)
    }
    /// Up and down go through the rows of cards before they leave them.
    @Test func theKeysReachEveryPalette() async {
        let s = await Stage(.ordinary(), config: "", vim: false)
        s.openSettings("colours")
        s.pressSettings("down down")
        let cards = s.settings.list.parts(of: "look.palette"), columns = cards.filter { $0.rect.minY == cards[0].rect.minY }.count, rows = (cards.count + columns - 1) / columns
        #expect(columns > 2 && s.settings.list.focus?.line == "look.palette" && s.settings.list.focus?.part == columns)
        s.pressSettings("right return")
        #expect(s.app.settings.palette == PalettePair.names[columns])
        for _ in 1..<rows { s.pressSettings("down") }
        #expect(s.settings.list.focus?.line == "look.appearance")
        s.settings.list.leaveFocus()
        s.pressSettings("end")
        #expect(s.settings.list.focus?.line == "colours/single", "the end, also from nowhere")
    }
    @Test func aPaletteThatIsNotThereIsSaid() async {
        let s = await Stage(.ordinary(), config: "[look]\npalette = \"gone\"\n", vim: false)
        #expect(s.app.look.palette == .dark && s.app.warning?.contains("“gone”") == true && !s.app.isConfigWrong)
        s.openSettings("colours")
        #expect(s.settings.list.cards[0].lines[0].help.contains("“gone”"))
        s.pressPart("look.palette", "Nord")
        #expect(s.app.warning == nil && accent(s) == "#8fbcbb")
    }
    @Test func anAccentAndSingleColours() async {
        let s = await Stage(.ordinary(), config: "", vim: false)
        s.openSettings("colours")
        s.pressPart("look.accent", "Blue")
        #expect(accent(s) == "#6596dc" && s.app.look.palette[.folder].hex == "#6596dc")
        s.settings.list.press("colours/single", 0)
        s.settings.list.press("colors.folder", 1)
        let field = s.settings.list.subviews.compactMap { $0 as? NSTextField }.first!
        field.stringValue = "blue"
        #expect(!s.settings.list.finishEditing())
        field.stringValue = "FF8800"
        #expect(s.settings.list.finishEditing() && s.app.look.palette[.folder].hex == "#ff8800" && accent(s) == "#6596dc")
        #expect(s.config?.contains("[colors]\nfolder = \"#ff8800\"") == true)
        s.pressPart("colors.folder", "back to the palette")
        #expect(s.app.look.palette[.folder].hex == "#6596dc")
        s.settings.search("folder icons")
        #expect(s.settings.list.rect(of: "colors.folder") != nil)
    }
    @Test func theColoursFileStillWins() async {
        let t = SettingsColoursTests.withKalon()
        t.file(".config/\(Product.command)/colors.toml", "accent = \"#123456\"\n")
        let s = await Stage(t, vim: false)
        #expect(accent(s) == "#123456" && s.app.look.palette[.panel].hex == "#0f1115")
        s.openSettings("colours")
        #expect(s.settings.list.cards[0].lines[0].help.contains("colors.toml"))
    }
    @Test func pictures() async {
        for dark in [true, false] {
            let s = await Stage(SettingsColoursTests.withKalon(), config: "", dark: dark, vim: false), side = dark ? "dark" : "light"
            s.openSettings("colours")
            s.pictureOfSettings("colours-\(side)")
            s.pressPart("look.palette", dark ? "Gruvbox" : "Rose Pine")
            s.pressPart("look.accent", dark ? "Teal" : "Purple")
            s.settings.list.press("colours/single", 0)
            s.settings.list.leaveFocus()
            s.settings.list.move(line: 100)
            s.pictureOfSettings("colours-single-\(side)")
            s.picture("colours-window-\(side)")
            s.openSettings("colours", size: NSSize(width: 480, height: 620))
            s.pictureOfSettings("colours-narrow-\(side)")
        }
        let s = await Stage(SettingsColoursTests.withKalon("eink = true"), dark: false, vim: false)
        s.picture("colours-ink")
    }
}
