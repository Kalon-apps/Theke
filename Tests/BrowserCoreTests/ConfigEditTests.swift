import Testing
@testable import BrowserCore

/// The settings window writes into a file that people write in, too.
@Suite struct ConfigEditTests {
    private let mine = """
        # Mine, 2026
        [look]   # how it looks
        font_size = 14    # larger, my eyes
        corner_radius = 4

        [list]
        # row_height = 32  # in points
        columns = [
          "kind",  # first
          "size",
        ]

        [keys]
        down = ["down", "ctrl+n"]
        """
    private func set(_ text: String, _ section: String, _ name: String, _ value: String?) throws -> String { try ConfigEdit.set(text, section, name, to: value) }

    @Test func aValueIsReplacedAndNothingElse() throws {
        #expect(try set(mine, "look", "font_size", "15") == mine.replacingOccurrences(of: "= 14 ", with: "= 15 "))
        #expect(try set(mine, "list", "columns", "[]") == mine.replacingOccurrences(of: "[\n  \"kind\",  # first\n  \"size\",\n]", with: "[]"))
    }
    @Test func aNewOneStandsUnderItsUsualValue() throws {
        #expect(try set(mine, "list", "row_height", "40").contains("# row_height = 32  # in points\nrow_height = 40\ncolumns"))
        #expect(try set(mine, "look", "icons", "\"system\"").contains("corner_radius = 4\nicons = \"system\"\n\n[list]"))
        #expect(try set(mine, "sidebar", "width", "220").hasSuffix("\"ctrl+n\"]\n\n[sidebar]\nwidth = 220\n"))
        #expect(try set("", "look", "icons", "\"system\"") == "[look]\nicons = \"system\"\n")
        #expect(try set("[look]", "look", "font_size", "9") == "[look]\nfont_size = 9")
        #expect(try set(mine, "colors.light", "accent", "\"#112233\"").hasSuffix("[colors.light]\naccent = \"#112233\"\n"))
    }
    @Test func backToTheUsualValue() throws {
        #expect(try set(mine, "look", "corner_radius", nil) == mine.replacingOccurrences(of: "corner_radius = 4\n", with: ""))
        #expect(try set(mine, "look", "font_size", nil).contains("\n# font_size = 14    # larger, my eyes\n"), "what somebody wrote is kept")
        #expect(try set(mine, "look", "icons", nil) == mine)
        #expect(try set("[look]\nfont_size = 9", "look", "font_size", nil) == "[look]\n")
    }
    @Test func otherWaysOfWriting() throws {
        #expect(try set("look.font_size = 9\n", "look", "font_size", "10") == "look.font_size = 10\n")
        #expect(try set("\u{FEFF}[look]\r\nfont_size = 9\r\n", "look", "font_size", "10") == "\u{FEFF}[look]\r\nfont_size = 10\r\n")
        #expect(try set("[look]\n\"font_size\" = 9", "look", "font_size", "10") == "[look]\n\"font_size\" = 10")
        #expect(try set("[ look ]\nfont = \"a # b\" # c\n[list]", "look", "font", "\"d\"") == "[ look ]\nfont = \"d\" # c\n[list]")
        // On one line it is left alone.
        #expect(throws: ConfigEdit.NotPossible(line: 1)) { try set("look = { font_size = 9 }", "look", "font_size", nil) }
        #expect(throws: ConfigEdit.NotPossible.self) { try set("look = { font_size = 9 }", "look", "font_size", "10") }
    }
    @Test func aFileWithAMistakeStaysAsItIs() {
        #expect(throws: Mistakes.self) { try set("[look\nfont_size = 9", "look", "font_size", "10") }
        #expect(throws: ConfigEdit.NotPossible.self) { try set("[look]", "look", "font_size", "1 0") }
    }
    /// Every setting of the starting file, set and taken back, leaves the file as it was.
    @Test func everySettingThereAndBack() throws {
        let start = Guides.startingFile(), usual = Settings()
        for row in SettingRow.all {
            let text = try set(start, row.section, row.name, row.write(usual))
            #expect(text.contains("\n# \(row.name) = \(row.write(usual))  # \(row.help)\n\(row.name) = "), "\(row.name) stands under its line")
            #expect(try Settings.parse(text) == usual && set(text, row.section, row.name, nil) == start, "\(row.name)")
        }
        for command in Command.allCases { #expect(try set(set(start, "keys", command.rawValue, "[\"f7\"]"), "keys", command.rawValue, nil) == start) }
    }
}
