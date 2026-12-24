import Foundation
import TestFolders
import Testing
@testable import BrowserCore

@Suite struct PaletteTests {
    private func pair(_ json: String, ink: Bool = false) -> PalettePair? { PalettePair.read(Data(json.utf8), isInk: ink) }
    private let small = ##"{"dark": {"surface": "#101014", "on_surface": "#eee", "primary": "#80a0ff80"}}"##

    @Test func theNamesOfKalonBecomeOurs() throws {
        let p = try #require(pair(##"{"dark": {"surface": "#101010", "on_surface": "#eeeeee", "primary": "#8080ff", "surface_container": "#202020", "surface_container_high": "#303030", "outline_variant": "#404040", "on_surface_variant": "#aaaaaa", "on_primary": "#000011", "error": "#ff0000"}}"##)).dark
        #expect([p[.panel], p[.window], p[.field], p[.line], p[.text], p[.muted], p[.accent], p[.on_accent]].map(\.hex) == ["#101010", "#202020", "#303030", "#404040", "#eeeeee", "#aaaaaa", "#8080ff", "#000011"])
        #expect(p[.folder].hex == "#8080ff" && p[.file].hex == "#aaaaaa" && p[.warning].hex == "#ff0000" && p[.on_selection].hex == "#eeeeee" && p[.selection].hex == "#292945")
    }
    @Test func whatIsMissingIsMixed() throws {
        let p = try #require(pair(small))
        #expect(p.light == p.dark, "one side serves both")
        #expect(p.dark[.accent].hex == "#80a0ff" && p.dark[.window].hex == "#1d1d21" && p.dark[.on_accent].hex == "#101014" && p.dark[.warning].hex == "#ffb4ab")
    }
    @Test func theOldNamesOfNoctalia() throws {
        let p = try #require(pair(##"{"light": {"mSurface": "#fafafa", "mOnSurface": "#111111", "mPrimary": "#336699", "mSurfaceVariant": "#e0e0e0", "mOutline": "#cccccc"}}"##)).light
        #expect(p[.panel].hex == "#fafafa" && p[.text].hex == "#111111" && p[.window].hex == "#e0e0e0" && p[.line].hex == "#cccccc")
    }
    @Test func anythingElseIsNoPalette() {
        for text in ["", "[]", "{}", ##"{"dark": {"surface": "#101010"}}"##, ##"{"dark": {"surface": "red", "on_surface": "#eee", "primary": "#fff"}}"##, ##"{"dark": 3}"##] { #expect(pair(text) == nil, "\(text)") }
    }
    @Test func inkOnPaperHasNoColourButTheWarning() throws {
        let p = try #require(pair(small, ink: true)).dark
        // Between charcoal and cream red is never less than blue by more than a shade.
        for role in Palette.Role.allCases where role != .warning && role != .selection { #expect(abs(p[role].red - p[role].green) < 0.03 && p[role].blue <= p[role].red + 0.03, "\(role) \(p[role].hex)") }
        #expect(p[.window] != p[.panel] && p[.field] != p[.window], "the areas stay apart")
        #expect(p[.text].contrast(with: p[.panel]) > 7 && p[.warning].hex == "#e09a8c")
        #expect(RGBA(hex: "#ffffff")!.ink.hex == "#f0ebdb" && RGBA(hex: "#000000")!.ink.hex == "#1a1a1f")
    }
    @Test func theKnownOnesCanBeRead() throws {
        #expect(PalettePair.names.count == 10 && PalettePair.named("nothing") == nil)
        for name in PalettePair.names {
            let pair = try #require(PalettePair.named(name))
            #expect(!pair.light.isDark && pair.dark.isDark, "\(name)")
            for p in [pair.light, pair.dark] {
                #expect(p[.text].contrast(with: p[.panel]) >= 4.5, "\(name)")
                #expect(p[.on_selection].contrast(with: p[.selection]) >= 3.5, "\(name) \(p[.on_selection].contrast(with: p[.selection]))")
            }
        }
    }
    @Test func anAccentBringsWhatGoesWithIt() {
        for hex in ["#d9716b", "#ffff00", "#102040"] {
            var p = Palette.dark
            p.wear(RGBA(hex: hex)!)
            #expect(p[.accent].hex == hex && p[.folder].hex == hex && p[.on_accent].contrast(with: p[.accent]) >= 4.5 && p[.selection] != Palette.dark[.selection], "\(hex)")
        }
    }
}

@Suite struct KalonTests {
    let home = TestFolder()
    private func palette(_ color: String) -> String { ##"{"dark": {"surface": "#101010", "on_surface": "#eeeeee", "primary": "\##(color)"}}"## }
    private func read() throws -> Kalon? { try Kalon.read(home: home.path) }

    @Test func withoutKalonThereIsNone() throws {
        #expect(try read() == nil)
        home.file(".config/kalon/kalon.toml", "[bar]\nheight = 32\n")
        #expect(try read() == nil, "no colours yet")
    }
    @Test func theWallpaperOrAPaletteOrAFile() throws {
        home.file("Library/Caches/Kalon/wallpaper-colors.json", palette("#aa0000"))
        home.file(".config/kalon/palettes/Nord.json", palette("#00aa00"))
        home.file("mine/c.json", palette("#0000aa"))
        func accent(_ theme: String) throws -> String? {
            home.file(".config/kalon/kalon.toml", "[bar]\nx = [1,\n 2]\n\n[theme] # colours\n\(theme)\n[launcher]\nthis is no toml\n")
            return try read()?.palette.dark[.accent].hex
        }
        #expect(try accent("") == "#aa0000")
        #expect(try accent("source = \"wallpaper\"") == "#aa0000")
        #expect(try accent("source = \"Nord\"") == "#00aa00")
        #expect(try accent("colors = \"~/mine/c.json\"") == "#0000aa")
        #expect(try accent("source = \"../../../mine/c\"") == nil, "a palette stands in its folder")
        _ = try accent("mode = \"light\"\neink = true")
        #expect(try read()?.isDark == false && read()?.palette.dark[.accent] == RGBA(hex: "#aa0000")!.ink)
        _ = try accent("mode = \"auto\"")
        #expect(try read()?.isDark == nil)
    }
    @Test func aMistakeThereIsNoAnswer() {
        home.file(".config/kalon/kalon.toml", "[theme]\nmode = \n")
        #expect(throws: Kalon.Unclear.self) { try read() }
    }
}
