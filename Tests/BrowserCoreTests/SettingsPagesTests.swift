import Testing
@testable import BrowserCore

@Suite struct SettingsPagesTests {
    /// Also rows that somebody adds to the table later.
    @Test func everySettingIsOnOnePageOnce() {
        let shown = SettingsPage.all().flatMap { $0.groups.flatMap { $0.items.map(\.row.key) } }
        #expect(shown.sorted() == SettingRow.all.map(\.key).sorted())
    }
    @Test func namesAreThereAndNotTwiceInAGroup() {
        let pages = SettingsPage.all()
        #expect(Set(pages.map(\.id)).count == pages.count)
        for page in pages {
            #expect(!page.title.isEmpty && !page.about.isEmpty && Set(page.groups.map(\.title)).count == page.groups.count)
            for group in page.groups { #expect(!group.items.isEmpty && Set(group.items.map(\.title)).count == group.items.count, "\(group.title)") }
        }
    }
    /// A misspelt value would show up as it is in the file.
    @Test func onlyRealValuesHaveNames() {
        for item in SettingsPage.all().flatMap({ $0.groups.flatMap(\.items) }) {
            guard case .choice(let values) = item.row.control else { continue }
            for name in item.names.keys { #expect(values.contains(name), "\(item.row.key): \(name)") }
        }
    }
    @Test func aRowTakesOnlyWhatFits() {
        var s = Settings()
        let size = SettingRow.all.first { $0.key == "look.font_size" }!
        #expect(size.isUsual(s) && size.take("15", into: &s) && s.fontSize == 15 && !size.isUsual(s))
        #expect(!size.take("99", into: &s) && !size.take("\"15\"", into: &s) && !size.take("1 5", into: &s) && s.fontSize == 15)
        let places = SettingRow.all.first { $0.key == "sidebar.places" }!
        #expect(places.take("[\"home\", \"~/a \\\"b\\\"\"]", into: &s) && places.texts(s) == ["home", "~/a \"b\""])
        #expect(places.control == .list(["home", "desktop", "documents", "downloads", "pictures", "music", "movies", "applications", "icloud", "trash"]))
    }
    @Test func theValueInTheFile() {
        #expect(ConfigEdit.value("\u{FEFF}[look]\r\nfont_size = 9 # x\r\n", "look", "font_size") == "9")
        #expect(ConfigEdit.value("[look]\n", "look", "font_size") == nil && ConfigEdit.value("[look", "look", "font_size") == nil)
    }
}
