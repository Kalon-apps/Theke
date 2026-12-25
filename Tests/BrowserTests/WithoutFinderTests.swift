import AppKit
import TestFolders
import Testing
@testable import Browser

/// What a person would otherwise do in the Finder, looked at afterwards through macOS and not through Theke.
@Suite(.serialized) @MainActor struct WithoutFinderTests {
    static let names = ["party \u{1F389} äö.txt", "cafe\u{301}.txt", "a:b.txt", "-minus.txt", " space before.txt", "two\nlines.txt", "\"quotes\" & $HOME `x`.txt", "Привет 你好.txt", String(repeating: "n", count: 240) + ".txt"]

    /// Copied, put into the Trash and put back, one after the other, by the commands of the window.
    @Test func namesWithSpecialSigns() async {
        let home = TestFolder.ordinary()
        for name in Self.names { home.file("strange/" + name, name) }
        func inside(_ folder: String) -> [String: String] {
            let all = (try? FileManager.default.contentsOfDirectory(atPath: home.path + "/" + folder)) ?? []
            return Dictionary(uniqueKeysWithValues: all.filter { !$0.hasPrefix(".") }.map { ($0.precomposedStringWithCanonicalMapping, home.text(folder + "/" + $0) ?? "?") })
        }
        let before = inside("strange"), s = await Stage.changing(home, at: "strange", vim: false)
        #expect(before.count == Self.names.count && s.pane.shown.count == before.count)
        await s.press("cmd+a cmd+c"); s.window.go(home.path + "/Empty"); await s.settle(); await s.press("cmd+v")
        #expect(inside("Empty") == before)
        await s.press("cmd+a"); s.window.run(.trash); await s.settle()
        #expect(inside("Empty").isEmpty && inside(".Trash") == before, "\(s.status)")
        s.window.go(home.path + "/.Trash"); await s.settle(); await s.press("cmd+a"); s.window.run(.put_back); await s.settle()
        #expect(inside("Empty") == before && inside(".Trash").isEmpty, "\(s.status) \(s.question ?? [])")
    }
    /// A program is a folder that macOS shows as one thing. Its copy is still one, with what may be run and its links.
    @Test func aPackageStaysWhole() async throws {
        let home = TestFolder.ordinary()
        home.file("Documents/Made up.app/Contents/Info.plist", "<plist version=\"1.0\"><dict><key>CFBundleIdentifier</key><string>test.made.up</string></dict></plist>")
        home.file("Documents/Made up.app/Contents/MacOS/run", "#!/bin/sh\n")
        chmod(home.path + "/Documents/Made up.app/Contents/MacOS/run", 0o755); symlink("MacOS/run", home.path + "/Documents/Made up.app/Contents/link")
        let s = await Stage.changing(home, at: "Documents", vim: false)
        await s.press("m a d e"); #expect(s.cursor == "Made up.app"); await s.press("escape cmd+c"); s.window.go(home.path + "/Empty"); await s.settle(); await s.press("cmd+v")
        let copy = home.path + "/Empty/Made up.app"
        #expect(try URL(fileURLWithPath: copy).resourceValues(forKeys: [.isPackageKey]).isPackage == true)
        #expect(FileManager.default.isExecutableFile(atPath: copy + "/Contents/MacOS/run"))
        #expect(try FileManager.default.destinationOfSymbolicLink(atPath: copy + "/Contents/link") == "MacOS/run")
    }
    /// The real request to macOS, on a small disk that was made for it.
    @Test(.enabled(if: SmallDisk.areWanted)) func aDiskIsEjected() async {
        let folder = TestFolder(), disk = await SmallDisk.made(in: folder, "APFS"), outside = RealOutside()
        func isThere() -> Bool { FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: nil)?.contains { $0.path == disk.path } == true }
        #expect(isThere())
        let isOut = await withCheckedContinuation { go in outside.eject(disk.path) { go.resume(returning: $0) } }
        #expect(isOut && !isThere())
    }
}
