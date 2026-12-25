import Foundation
import Testing
@testable import BrowserCore

/// Everything a person reads uses the words of Finder and of the menus of macOS. The old ones only help a search.
@Suite struct StandardNamesTests {
    @Test func everyCommandHasATitleOfItsOwn() {
        #expect(Set(Command.all.map { $0.title.lowercased() }).count == Command.all.count)
        #expect(Set(Command.Group.allCases.map(\.rawValue)).count == Command.Group.allCases.count)
    }
    @Test func titlesAreInTitleCase() {
        let small: Set<String> = ["a", "an", "and", "as", "by", "for", "in", "of", "on", "or", "the", "to", "with", "macOS"]
        let settings = SettingsPage.all().flatMap { page in [page.title] + page.groups.flatMap { [$0.title] + $0.items.map(\.title) } }
        for title in Command.all.map(\.title) + Command.Group.allCases.map(\.rawValue) + settings {
            for (i, word) in title.split(separator: " ").enumerated() where i == 0 || !small.contains(String(word)) {
                #expect(word.first!.isUppercase || !word.first!.isLetter, "\(title)")
            }
        }
    }

    /// What things were called before, and words that belong to those names.
    private var former: [String] {
        let pages = SettingsPage.all()
        return Command.formerTitles.values + Command.Group.allCases.map(\.former)
            + pages.flatMap { [$0.former] + $0.groups.flatMap { [$0.former] + $0.items.map(\.former) } }
    }
    private static let gone = ["for good", "other side", "olour ", "olours ", "Behaviour", "Usual value", "Back to the usual", "keys of your own", "One more key", "Press a key", "is called that", "Go on", "Keep both",
                               "Bigger", "Smaller", "Terminal here", "Recent places", "Look inside", "Quick preview", "The whole disk", "the Finder", "No program", "there is no program"]

    private static let plain: Set<String> = ["The Trash", "Hidden files", "Make an alias", "Mounted disk images", "All commands", "Changing files"]

    private func check(_ text: String, _ place: String) {
        for old in Set(former) where !old.isEmpty {
            // One old word may be a part of a new name, and some of the old names are also plain English in a sentence. They only must not stand alone.
            if StandardNamesTests.plain.contains(old) { #expect(text != old, "\(place): “\(text)”") } else if old.contains(" ") { #expect(!text.contains(old), "\(place): “\(text.prefix(120))” has “\(old)”") }
        }
        for old in StandardNamesTests.gone { #expect(!text.contains(old), "\(place): “\(text.prefix(120))” has “\(old)”") }
    }
    @Test func noOldNameIsLeftInTheListsAndPages() {
        let titles = Command.all.map(\.title) + Command.Group.allCases.map(\.rawValue)
        let settings = SettingsPage.all().flatMap { page in [page.title, page.about] + page.groups.flatMap { [$0.title] + $0.items.flatMap { [$0.title, $0.help] + $0.names.values } } }
        for text in titles + settings + SettingRow.all.map(\.help) + SettingRow.sectionHelp.values + Palette.Role.allCases.map(\.help) { check(text, "lists") }
        for line in (Guides.startingFile() + Guides.keysPage() + Guides.settingsPage()).split(separator: "\n") { check(String(line), "pages") }
        let one = Set(Command.formerTitles.values).filter { !$0.contains(" ") }
        for title in titles { #expect(!one.contains(title), "\(title)") }
    }
    /// Messages, questions, buttons and hints: every text in the program itself.
    @Test func noOldNameIsLeftInTheProgram() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        var count = 0
        for module in ["BrowserCore", "Browser", "FileWorker", "Archives"] {
            let folder = root.appendingPathComponent("Sources/" + module)
            for name in try FileManager.default.contentsOfDirectory(atPath: folder.path) where name.hasSuffix(".swift") {
                for line in try String(contentsOf: folder.appendingPathComponent(name), encoding: .utf8).split(separator: "\n") {
                    let line = line.trimmingCharacters(in: .whitespaces)
                    // Comments, and the words that only help a search.
                    if line.hasPrefix("//") || line.contains("former: \"") || line.contains("words: ") || line.contains("return [\"") || line.contains("test.accepts(") || line.hasPrefix(".") && line.hasSuffix("\",") || line.hasPrefix("case .") && line.contains(": \"") && name == "Command.swift" { continue }
                    for (i, text) in line.components(separatedBy: "\"").enumerated() where i % 2 == 1 { check(text, name); count += 1 }
                }
            }
        }
        #expect(count > 1500, "they were found")
        for file in ["README.md", "docs/guide.md"] {
            for line in try String(contentsOf: root.appendingPathComponent(file), encoding: .utf8).split(separator: "\n") {
                for old in StandardNamesTests.gone + ["⌘", "⇧", "⌥", "⌃"] { #expect(!line.contains(old), "\(file): \(line)") }
            }
        }
    }
    @Test func oldNamesAreStillFound() {
        for (command, old) in Command.formerTitles { #expect(NameTest(words: old).accepts(([command.title] + command.otherWords).joined(separator: " ")), "\(old)") }
        #expect(Command.look_inside.otherWords.contains("Look inside") && Command.Group.changing.former == "Changing files")
    }

    @Test func keysAreWrittenOut() {
        func spelled(_ keys: String) -> String { KeySequence(keys: keys)!.spelled }
        #expect(spelled("cmd+o") == "Cmd + O")
        #expect(spelled("cmd+shift+h") == "Shift + Cmd + H")
        #expect(spelled("return") == "Return" && spelled("backspace") == "Backspace" && spelled("pagedown") == "Page Down" && spelled("home") == "Home" && spelled("escape") == "Esc")
        #expect(spelled("cmd+up") == "Cmd + Up Arrow")
        #expect(spelled("cmd++") == "Cmd + Plus" && spelled("cmd+-") == "Cmd + Minus" && spelled("cmd+,") == "Cmd + Comma")
        #expect(spelled("ctrl+alt+shift+cmd+f5") == "Ctrl + Option + Shift + Cmd + F5")
        #expect(spelled("g g") == "G then G" && spelled("G") == "Shift + G")
        // No sign of macOS is left in any of them, and no two look the same.
        let all = Command.all.flatMap { $0.info.keys + $0.info.vim }.map { KeySequence(keys: $0)! }
        for one in all { #expect(!one.spelled.contains { "⌘⇧⌥⌃⌫↩⇥←→↑↓↖↘⇞⇟".contains($0) }, "\(one.spelled)") }
        #expect(Set(all.map(\.spelled)).count == Set(all.map(\.written)).count)
    }
}
