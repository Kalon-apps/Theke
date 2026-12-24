import Foundation
import Testing
@testable import BrowserCore

@Suite struct SettingsTests {
    private func mistake(_ text: String) -> String {
        do { _ = try Settings.parse(text); return "none" } catch { return "\(error)" }
    }

    @Test func anEmptyFileGivesTheUsualValues() throws { #expect(try Settings.parse("") == Settings()) }

    @Test func valuesAreRead() throws {
        let s = try Settings.parse("""
            [general]
            typing = "search"
            start_in = "~/Projects"
            terminal_command = ["kitty", "{folder}"]
            [list]
            row_height = 24.5
            columns = ["changed", "size"]
            size_width = 120
            sort = "changed"
            reverse = true
            clock = "12h"
            """)
        #expect(s.typing == .search && s.startIn == "~/Projects" && s.terminalCommand == ["kitty", "{folder}"])
        #expect(s.rowHeight == 24.5 && s.columns == [.changed, .size] && s.widths[.size] == 120 && s.widths[.kind] == 110)
        #expect(s.sort == Sort(key: .changed, reversed: true) && s.clock == .h12)
    }

    /// Reads back every usual value, so a row that writes one field and reads another is found.
    @Test func everyRowReadsWhatItWrites() throws {
        #expect(Set(SettingRow.all.map(\.section)) == Set(SettingRow.sections))
        #expect(Set(SettingRow.all.map { $0.section + "." + $0.name }).count == SettingRow.all.count)
        for row in SettingRow.all {
            #expect(!row.help.isEmpty)
            let text = "[\(row.section)]\n\(row.name) = \(row.write(Settings()))"
            #expect(try Settings.parse(text) == Settings(), "\(row.name)")
        }
    }

    /// Changes each flag, number and choice and sees that exactly this row now writes something else.
    @Test func everyRowChangesOnlyItself() throws {
        for row in SettingRow.all {
            let usual = row.write(Settings())
            let other: String
            switch usual {
            case _ where row.name == "palette": other = "\"nord\""
            case _ where row.name == "accent": other = "\"#123456\""
            case "true": other = "false"
            case "false": other = "true"
            case _ where Double(usual) != nil: other = String(Int(Double(usual)! + 1))
            case _ where row.accepts.contains("\" or \""): other = row.accepts.components(separatedBy: " or ").first { $0 != usual }!
            case _ where usual.hasPrefix("["): other = row.name == "columns" ? "[\"added\"]" : "[\"x\"]"
            default: other = "\"/x\""
            }
            let s = try Settings.parse("[\(row.section)]\n\(row.name) = \(other)")
            for r in SettingRow.all { #expect((r.write(s) != r.write(Settings())) == (r.section == row.section && r.name == row.name), "\(row.name) and \(r.name)") }
        }
    }

    @Test func mistakesNameTheirLineAndTheRightWord() {
        #expect(mistake("[list]\n\nrow_hight = 20") == "line 3: [list] has no \"row_hight\". Did you mean \"row_height\"?")
        #expect(mistake("[list]\nrow_height = 5") == "line 2: \"row_height\" must be a number from 18 to 80")
        #expect(mistake("[list]\nrow_height = \"big\"") == "line 2: \"row_height\" must be a number from 18 to 80")
        #expect(mistake("[lst]\na = 1") == "line 1: there is no section [lst]. Did you mean \"list\"?")
        #expect(mistake("view = \"list\"") == "line 1: \"view\" stands outside of a section such as [list]")
        #expect(mistake("[list]\nview = \"tiles\"") == "line 2: \"view\" must be \"list\" or \"columns\" or \"grid\"")
        #expect(mistake("[list]\nview = \"list") == "line 2: unterminated string")
        #expect(mistake("[list]\ncolumns = [\"size\", \"size\"]").hasPrefix("line 2: \"columns\" must be a list out of"))
        #expect(mistake("[list]\nview = 1\nsort = 2") == "line 2: \"view\" must be \"list\" or \"columns\" or \"grid\" (and 1 more)")
        #expect(mistake("[general]\nstart_in = \"Projects\"") == "line 2: \"start_in\" must be \"home\", \"last\" or a folder")
        #expect(mistake("[colors]\naccent = \"red\"") == "line 2: \"accent\" must be a colour such as \"#d8b4a0\"")
        #expect(mistake("[colors.dark]\nacent = \"#000000\"") == "line 2: \"acent\" is not a colour. Did you mean \"accent\"?")
    }

    @Test func mistakesInKeys() {
        #expect(mistake("[keys]\ndwn = \"j\"") == "line 2: there is no command \"dwn\". Did you mean \"down\"?")
        #expect(mistake("[keys]\ndown = [\"hyper+j\"]").hasPrefix("line 2: \"hyper+j\" is not a key"))
        #expect(mistake("[keys]\ndown = 4").hasPrefix("line 2: \"down\" must be a key"))
        #expect(mistake("[keys]\nup = \"n\"\ndown = \"n\"") == "line 3: \"n\" is already used by \"up\"")
        #expect(mistake("[keys]\nfirst = \"x x\"\ndown = \"x\"") == "line 3: \"x\" is already used by \"first\"")
    }

    @Test func theStartingFileIsRightAndChangesNothing() throws {
        let file = Guides.startingFile()
        #expect(try Settings.parse(file) == Settings())
        // With every line switched on it still says the same.
        let on = file.split(separator: "\n").map { $0.hasPrefix("# ") && $0.contains(" = ") && !$0.contains("example") ? String($0.dropFirst(2)) : String($0) }
        var s = try Settings.parse(on.joined(separator: "\n"))
        #expect(s.keys.count == Command.all.count)
        s.keys = [:]
        s.colors = ColorChoice()
        #expect(s == Settings())
    }

    @Test func thePagesNameEverything() {
        let settings = Guides.settingsPage(), keys = Guides.keysPage()
        #expect(repository("docs/settings.md") == settings && repository("docs/keys.md") == keys, "run make docs")
        for row in SettingRow.all { #expect(settings.contains("| `\(row.name)` |")) }
        for role in Palette.Role.allCases { #expect(settings.contains("| `\(role.rawValue)` |")) }
        for command in Command.all { #expect(keys.contains("| `\(command.rawValue)` |")) }
    }
}

@Suite struct RememberedTests {
    @Test func whatWasDraggedStaysUntilTheFileChanges() {
        let file = Settings()
        var shown = file
        shown.sidebarWidth = 260
        shown.widths[.size] = 99
        shown.showHidden = true
        shown.sortBy = .changed
        var kept = Remembered()
        kept.keep(shown, over: file)
        let again = Remembered.load(kept.data())
        #expect(again == kept && again.apply(to: file) == shown)
        var edited = file
        edited.sidebarWidth = 180
        let now = again.apply(to: edited)
        #expect(now.sidebarWidth == 180 && now.showHidden && now.widths[.size] == 99)
    }
    @Test func aDamagedFileIsAsGoodAsNone() {
        #expect(Remembered.load(Data("{\"frame\": 3".utf8)) == Remembered())
        #expect(Remembered.load(nil) == Remembered())
    }
}

@Suite struct ColorTests {
    @Test func hexBothWays() {
        #expect(RGBA(hex: "#d8b4a0")?.hex == "#d8b4a0")
        #expect(RGBA(hex: "#d8b4a080")?.hex == "#d8b4a080")
        for bad in ["d8b4a0", "#d8b4a", "#d8b4ag", "#+d8b4a", ""] { #expect(RGBA(hex: bad) == nil) }
    }
    @Test func theNearerFileWins() throws {
        let kalon = try ColorChoice.parse("accent = \"#111111\"\ntext = \"#222222\"\n[dark]\nline = \"#333333\"")
        let own = try Settings.parse("[colors]\naccent = \"#444444\"").colors
        let p = own.apply(to: kalon.apply(to: .dark, dark: true), dark: true)
        #expect(p[.accent].hex == "#444444" && p[.text].hex == "#222222" && p[.line].hex == "#333333" && p[.panel] == Palette.dark[.panel])
        #expect(kalon.apply(to: .light, dark: false)[.line] == Palette.light[.line])
    }
    @Test func aMistakeInTheColorsFileHasALine() {
        #expect(throws: Mistakes.self) { try ColorChoice.parse("\naccent = 3") }
        #expect(throws: Mistakes(TOMLError(message: "expected '='", line: 2))) { try ColorChoice.parse("\naccent") }
    }
    @Test func theBuiltInColoursCanBeRead() {
        for p in [Palette.dark, .light] {
            for back in [Palette.Role.window, .panel, .field] {
                #expect(p[.text].contrast(with: p[back]) >= 7)
                #expect(p[.muted].contrast(with: p[back]) >= 4, "\(p[.muted].hex) on \(back)")
            }
            #expect(p[.on_accent].contrast(with: p[.accent]) >= 4.5)
            #expect(p[.on_selection].contrast(with: p[.selection]) >= 7)
            #expect(p[.warning].contrast(with: p[.window]) >= 4.5)
            #expect(p[.folder].contrast(with: p[.panel]) >= 3)
        }
        #expect(Palette.dark.isDark && !Palette.light.isDark)
    }
    @Test func aPaletteKnowsWhetherItIsDark() throws {
        #expect(try ColorChoice.parse("panel = \"#101010\"").isDark == true)
        #expect(try ColorChoice.parse("panel = \"#fefefe\"").isDark == false)
        #expect(try ColorChoice.parse("accent = \"#fefefe\"").isDark == nil)
    }
}

/// A file of this repository.
func repository(_ path: String) -> String? {
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    return try? String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
}

/// The two files that let Kalon write colors.toml.
@Suite struct KalonThemeTests {
    @Test func theTemplateGivesEveryColour() throws {
        let template = try #require(repository("kalon/\(Product.command)-colors.toml"))
        let filled = template.replacingOccurrences(of: #"\{\{colors\.[a-z_]+\.default\.hex\}\}"#, with: "#102030", options: .regularExpression)
        let palette = try ColorChoice.parse(filled).apply(to: .light, dark: false)
        for role in Palette.Role.allCases { #expect(palette[role].hex == "#102030", "\(role)") }
    }
    @Test func theEntryPointsToTheRightPlaces() throws {
        let text = try #require(repository("kalon/apps.toml")), app = try #require(TOMLParser.parse(text).values[Product.command]?.table)
        #expect(app["name"]?.string == Product.name && app["needs"]?.string == "~/.config/\(Product.command)")
        #expect(text.contains("{ from = \"\(Product.command)-colors.toml\", to = \"~/.config/\(Product.command)/colors.toml\" }"))
    }
}

@Suite struct FolderViewMemoryTests {
    @Test func atMostSoManyAndTheOldestGo() {
        var memory = Remembered()
        for i in 0..<Remembered.mostFolders { memory.keep(.init("/\(i)", view: .grid, sort: .name, reversed: false, group: .none)) }
        // Chosen again, so it is the newest now.
        memory.keep(.init("/0", view: .list, sort: .size, reversed: true, group: .kind))
        memory.keep(.init("/new", view: .grid, sort: .name, reversed: false, group: .none))
        #expect(memory.view(of: "/1") == nil && memory.view(of: "/2") != nil && memory.view(of: "/0")?.sort == .size && memory.view(of: "/new") != nil)
        #expect(Remembered.load(memory.data()) == memory)
    }
}
