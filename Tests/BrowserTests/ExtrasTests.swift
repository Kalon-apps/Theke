import AppKit
import BrowserCore
import TestFolders
import Testing
import UniformTypeIdentifiers
@testable import Browser

/// Programs, sharing, services, servers and disks. macOS itself is never asked: the stand-in for it only notes what it would have been.
@Suite(.serialized) @MainActor struct ExtrasTests {
    private func stage(_ folder: String = "Downloads", dark: Bool = true) async -> Stage {
        let t = TestFolder.ordinary()
        for name in ["Editor", "Pictures Plus", "Alpha"] { t.folder("Programs/\(name).app/Contents") }
        t.file("Programs/readme.txt")
        let s = await Stage.changing(t, at: folder, dark: dark, vim: false)
        s.outside.programFolders = [t.path + "/Programs", t.path + "/Nothing"]
        return s
    }
    private func press(_ menu: NSMenu, _ titles: String...) {
        var menu = menu
        for title in titles.dropLast() { menu = menu.items.first { $0.title == title }!.submenu! }
        let line = menu.items.first { $0.title == titles.last }!
        _ = line.target?.perform(line.action)
    }

    @Test(arguments: [true, false]) func anyProgramCanOpenAFile(dark: Bool) async {
        let s = await stage(dark: dark)
        press(s.window.openWithMenu(), "Other…"); await s.settle()
        #expect(s.window.palette?.found.map(\.title) == ["Alpha", "Editor", "Pictures Plus"])
        s.picture("programs-" + (dark ? "dark" : "light"))
        await s.press("edi return")
        #expect(s.window.palette == nil && s.outside.notes == ["open \(s.home.path)/Downloads/one.jpg with \(s.home.path)/Programs/Editor.app"])
    }
    @Test func theUsualProgramOfAKindCanBeChanged() async {
        let s = await stage()
        press(s.window.openWithMenu(), "Always Open “.jpg” With", "Other…"); await s.settle()
        await s.press("alp return")
        #expect(s.outside.notes == ["always public.jpeg with \(s.home.path)/Programs/Alpha.app"])
        #expect(s.status == "“.jpg” files now open with Alpha")
        await s.press("cmd+a")
        #expect(!s.window.openWithMenu().items.contains { $0.title.hasPrefix("Always") }, "not for several kinds at once")
    }
    @Test func aListForFilesThatAreGoneDoesNothing() async {
        let s = await stage()
        press(s.window.openWithMenu(), "Other…"); await s.settle()
        s.home.remove("Downloads/one.jpg")
        s.pane.refresh(); await s.settle()
        await s.press("return")
        #expect(s.outside.notes.isEmpty && s.status.contains("just changed"))
    }
    @Test func sharing() async {
        let s = await stage()
        await s.press("cmd+a")
        s.window.run(.share)
        #expect(s.outside.notes == ["share " + ["one.jpg", "three.jpg", "two.zip"].map { s.home.path + "/Downloads/" + $0 }.joined(separator: " ")])
    }
    @Test func servicesGetTheSelectedFiles() async throws {
        let s = await stage(), window = s.window.window, board = NSPasteboard(name: .init("theke-test-\(UUID().uuidString)"))
        defer { board.releaseGlobally() }
        #expect(window.validRequestor(forSendType: .fileURL, returnType: nil) as? NSWindow === window)
        #expect(window.validRequestor(forSendType: .rtf, returnType: nil) == nil && window.validRequestor(forSendType: .fileURL, returnType: .string) == nil)
        #expect(window.writeSelection(to: board, types: [.fileURL]) && s.outside.files(on: board) == [s.home.path + "/Downloads/one.jpg"])
        s.window.go(s.home.path + "/Empty"); await s.settle()
        #expect(window.validRequestor(forSendType: .fileURL, returnType: nil) == nil)
    }

    @Test(arguments: [true, false]) func connectingToAServer(dark: Bool) async {
        let s = await stage(dark: dark)
        await s.press("cmd+k")
        #expect(s.window.palette?.found.isEmpty == true)
        await s.press("nas.local/films return")
        #expect(s.outside.notes == ["open smb://nas.local/films"])
        await s.press("cmd+k"); await s.press("afp://me:secret@old"); await s.press("return")
        #expect(s.outside.notes.last == "open afp://me:secret@old")
        #expect(s.app.servers == ["afp://me@old", "smb://nas.local/films"], "a password is never kept")
        await s.press("cmd+k")
        #expect(s.window.palette?.found.map(\.title) == ["afp://me@old", "smb://nas.local/films", "Clear Recent Servers"])
        s.picture("servers-" + (dark ? "dark" : "light"))
        await s.press("films return")
        #expect(s.app.servers.first == "smb://nas.local/films")
        await s.press("cmd+k up return")
        #expect(s.app.servers.isEmpty)
    }
    @Test func ejectingTheDiskOneIsIn() async {
        let s = await stage()
        s.app.show([Disk(name: "Mac", path: "/", free: 1, total: 2, canEject: false), Disk(name: "Stick", path: s.home.path + "/Downloads", free: 1, total: 2, canEject: true)])
        await s.press("cmd+e"); await s.settle()
        #expect(s.outside.notes == ["eject \(s.home.path)/Downloads"] && s.folder == "" && s.status == "“Stick” was ejected and can be removed")
        await s.press("cmd+e")
        #expect(s.outside.notes.count == 1 && s.status.contains("“Mac” can't be ejected"))
    }
    @Test func theFolderOfPrograms() async {
        let s = await stage()
        await s.press("cmd+shift+a")
        #expect(s.folder == "/Programs" && s.rows.count == 4)
    }
}
