import AppKit
import BrowserCore
import TestFolders
import Testing
@testable import Browser

/// The user's own commands in the window, and how programs are started. Only harmless programs of macOS run.
@Suite(.serialized) @MainActor struct RunningTests {
    private let file = """
    [say]
    name = "Say the names"
    run = ["/bin/echo", "{files}"]
    key = "cmd+shift+y"
    [where]
    name = "Where am I"
    run = ["/bin/echo", "{folder}"]
    """
    private func stage(_ text: String?) async -> Stage {
        let home = TestFolder.ordinary()
        if let text { home.file(".config/theke/commands.toml", text) }
        return await Stage(home, at: "Downloads", vim: false)
    }

    @Test func theKeyStartsItForTheChosenFiles() async {
        let s = await stage(file)
        await s.press("cmd+a")
        await s.press("cmd+shift+y")
        #expect(s.outside.started.count == 1 && s.outside.started.first?.program == "/bin/echo" && s.outside.started.first?.folder == s.home.path + "/Downloads")
        #expect(s.outside.started.first?.arguments == s.pane.chosenPaths && s.status == "“Say the names” is done", "\(s.status)")
    }
    @Test func theyAreInTheMenuTheListAndTheKeys() async {
        let s = await stage(file)
        let more = s.window.menuForRows().items.first { $0.title == "More" }?.submenu
        #expect(more?.items.suffix(2).map(\.title) == ["Say the names", "Where am I"])
        #expect(s.window.menuForFolder().items.last?.submenu?.items.map(\.title) == ["Say the names", "Where am I"])
        await s.press("cmd+shift+p")
        await s.press("w h e r e space a m")
        s.picture("own-command-list")
        await s.press("return")
        #expect(s.outside.started.map(\.arguments) == [[s.home.path + "/Downloads"]], "\(s.outside.started)")
        await s.press("cmd+/")
        s.picture("own-command-keys")
    }
    @Test func withoutTheFileNothingChanges() async {
        let s = await stage(nil)
        #expect(!s.window.menuForFolder().items.contains { $0.title == "More" })
        await s.press("cmd+shift+y")
        #expect(s.outside.started.isEmpty)
    }
    @Test func aMistakeIsSaidAndASavedFileCounts() async {
        let s = await stage("[x]\nname = \"n\"\n")
        #expect(s.app.warning == "commands.toml, line 2: \"run\" must be a list: the program, then what it is given", "\(s.app.warning ?? "none")")
        s.home.file(".config/theke/commands.toml", file)
        s.app.filesChanged()
        #expect(s.app.warning == nil && s.app.ownCommands.count == 2)
    }

    private func end(_ program: String, _ arguments: [String], in folder: String) async -> String? {
        await withCheckedContinuation { c in Running.start(program, arguments, in: folder) { c.resume(returning: $0) } }
    }
    @Test func howItEndedIsTold() async {
        let folder = TestFolder()
        folder.file("$(touch made); 'x' .txt", "")
        #expect(await end("/bin/ls", [folder.path + "/$(touch made); 'x' .txt"], in: folder.path) == nil)
        #expect(!FileManager.default.fileExists(atPath: folder.path + "/made"), "no shell reads the names")
        #expect(await end("/usr/bin/false", [], in: folder.path) == "it failed with error 1")
        #expect(await end("/bin/ls", ["not-there"], in: folder.path) == "ls: not-there: No such file or directory")
        #expect(await end(folder.path + "/nothing", [], in: folder.path) == folder.path + "/nothing can't be started")
    }
}
