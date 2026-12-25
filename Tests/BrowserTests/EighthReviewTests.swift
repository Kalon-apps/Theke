import AppKit
import BrowserCore
@testable import FileWorker
import TestFolders
import Testing
@testable import Browser

/// What the eighth reviewer of changing files found.
@Suite(.serialized) @MainActor struct EighthReviewTests {
    private func type(_ text: String, _ s: Stage) { (s.window.window.firstResponder as? NSTextView)?.insertText(text, replacementRange: NSRange(location: NSNotFound, length: 0)) }
    @Test func aQuestionGivesTheKeysBackToRenameMany() async {
        let s = await Stage.changing(at: "Documents")
        await s.press("cmd+a cmd+shift+r a")
        s.window.tell("Something", "else")
        await s.press("escape b")
        #expect(s.window.question == nil && s.window.renameSheet?.rule.find == "ab", "\(s.window.renameSheet?.rule.find ?? "nil")")
    }
    @Test func aQuestionGivesTheKeysBackToTheFilter() async {
        let s = await Stage.changing(at: "Documents", vim: false)
        await s.press("cmd+f p")
        s.window.tell("Something", "else")
        await s.press("escape l")
        #expect(s.pane.finding?.text == "pl", "\(String(describing: s.pane.finding))")
    }
    @Test func aQuestionGivesTheKeysBackToThePath() async {
        let s = await Stage.changing(at: "Documents", vim: false)
        await s.press("cmd+l"); type("~/Dow", s)
        s.window.tell("Something", "else")
        #expect(s.window.question != nil)
        await s.press("escape")
        type("nloads", s); await s.press("enter")
        #expect(s.folder == "/Downloads", "\(s.folder)")
    }
    @Test func aNameWithTheSlashOfTheFinderCanBeCompressed() async {
        let s = await Stage.changing(at: "Documents")
        s.home.file("Documents/12:2023.pdf", "x")
        s.window.go(s.home.path + "/Documents", item: "12:2023.pdf"); await s.settle()
        s.window.run(.compress); await s.settle()
        #expect(s.has("Documents/12:2023.pdf.zip"), "\(s.status)")
        s.window.go(s.home.path + "/Documents", item: "12:2023.pdf"); await s.settle()
        s.window.run(.compress_as); await s.settle(); await s.press("tab enter")
        #expect(s.has("Documents/12:2023.pdf.tar.gz"), "\(s.status) \(s.question ?? [])")
    }
    @Test func aVeryLongNameIsCutForTheArchive() async {
        let s = await Stage.changing(at: "Documents"), long = String(repeating: "n", count: 251) + ".txt"
        s.home.file("Documents/" + long, "x")
        s.window.go(s.home.path + "/Documents", item: long); await s.settle()
        s.window.run(.compress); await s.settle()
        #expect(s.rows.contains { $0.hasSuffix("n.zip") || $0.hasSuffix(".zip") && $0.hasPrefix("nnn") }, "\(s.status)")
    }
    /// The second press comes before the first change is done.
    @Test func theTrashKeyPressedTwiceDoesItOnce() async {
        let s = await Stage.changing(at: "Downloads", vim: false), before = s.rows.count
        Press.send("cmd+backspace", to: s.window); Press.send("cmd+backspace", to: s.window)
        await s.settle()
        #expect(s.rows.count == before - 1 && s.status.hasPrefix("Moved"), "\(s.status)")
    }
    @Test func aSentenceBeginsWithACapitalLetter() async {
        let s = await Stage.changing(at: "Documents")
        s.window.finished(Outcome(title: "Compress", problems: [.init(name: "", trouble: .colon)]), "", isAlone: false, since: .now()); await s.settle()
        #expect((s.status + (s.question ?? []).joined()).contains("Failed. A name"), "\(s.status)")
    }
    @Test func nothingNewIsMadeInTheTrash() async {
        let s = await Stage.changing(at: "Downloads", vim: false)
        s.home.folder(".Trash")
        await s.press("cmd+c")
        s.window.go(s.home.path + "/.Trash"); await s.settle()
        for keys in ["cmd+v", "cmd+shift+n"] {
            await s.press(keys)
            #expect(s.question == nil && s.rows.isEmpty && s.status.contains("Trash"), "\(keys): \(s.status)")
        }
    }
    /// What can't be done now doesn't come first.
    @Test func commandsThatAreSwitchedOffComeLast() async {
        let s = await Stage(at: "Documents")
        s.window.run(.command_palette); await s.settle()
        let all = s.window.palette?.found ?? []
        #expect(all.first?.note == nil && all.drop { $0.note == nil }.allSatisfy { $0.note != nil }, "\(all.map(\.title))")
    }
    @Test func aFileOfPinsInAnotherWritingIsNotReplaced() async {
        let s = await Stage.changing(at: "Documents"), own = Data([0x2f, 0x74, 0xe4, 0x0a])
        try! own.write(to: URL(fileURLWithPath: s.app.surroundings.pinsFile))
        s.window.run(.pin_folder); await s.settle()
        #expect(FileManager.default.contents(atPath: s.app.surroundings.pinsFile) == own)
    }
}

@Suite struct EighthReviewTextTests {
    @Test func mixedEndsOfLinesStay() throws {
        let text = "# one\r\n[general]\nkeys = \"vim\"\r\n# two\n\n[look]\r\n"
        #expect(try ConfigEdit.set(text, "general", "keys", to: "\"normal\"") == text.replacingOccurrences(of: "vim", with: "normal"))
        #expect(try ConfigEdit.set(text, "general", "keys", to: nil) == text.replacingOccurrences(of: "keys = \"vim\"\r\n", with: ""))
    }
    @Test func aLineBreakInATextIsWrittenSoThatItCanBeRead() throws {
        #expect(SettingRow.quoted("a\nb") == #""a\nb""#)
    }
}

@Suite struct PatternTimeTests {
    /// Some patterns would try for hours.
    @Test func aPatternThatTakesTooLongIsGivenUp() {
        var rule = RenameRule()
        rule.isPattern = true; rule.find = #"(\w+\s?)+:"#
        let items = (0..<50).map { RenameRule.Item(name: "Rechnung Dezember Nachtrag Muster GmbH \($0).pdf", ending: ".pdf", changed: 1) }, began = Date()
        let preview = rule.preview(items, others: [], ignoresCase: true) { _, _ in nil }
        #expect(preview.mistake == "The regular expression takes too long" && !preview.isReady && Date().timeIntervalSince(began) < 5)
    }
    @Test func aPatternOvertakenByTypingEnds() {
        var rule = RenameRule()
        rule.isPattern = true; rule.find = #"(\w+\s?)+:"#
        let began = Date()
        _ = rule.preview([.init(name: "Rechnung Dezember Nachtrag Muster GmbH.pdf", ending: ".pdf", changed: 1)], others: [], ignoresCase: true, goOn: { false }) { _, _ in nil }
        #expect(Date().timeIntervalSince(began) < 0.5)
    }
}
