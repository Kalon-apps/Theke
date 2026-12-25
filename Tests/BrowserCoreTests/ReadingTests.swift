import Foundation
import TestFolders
import Testing
@testable import BrowserCore

@Suite struct ReadingTests {
    let folder = TestFolder()

    private func read() throws -> [String: Entry] {
        let l = try FolderReader.read(folder.path)
        return Dictionary(uniqueKeysWithValues: (0..<l.count).map { (l.name($0), l.entries[$0]) })
    }

    @Test func everyItemOnceWithItsValues() throws {
        folder.file("a.txt", "hello", changed: 1_700_000_000)
        folder.file("Überblick – ø.md", "x")
        folder.file("line\nbreak")
        folder.folder("sub")
        let all = try read()
        #expect(Set(all.keys.map(\.precomposedStringWithCanonicalMapping)) == ["a.txt", "Überblick – ø.md", "line\nbreak", "sub"])
        #expect(all["a.txt"]?.size == 5)
        #expect(all["a.txt"]?.modified == 1_700_000_000)
        #expect((all["a.txt"]?.created ?? 0) > 0 && (all["a.txt"]?.added ?? 0) > 1_700_000_000)
        #expect(all["a.txt"]?.flags == [])
        #expect(all["sub"]?.flags == .folder)
        #expect(all["sub"]?.opensAsFolder == true)
    }

    /// More items than fit in one step of the reading, compared with macOS's own list.
    @Test func manyItemsComeCompletely() throws {
        for i in 0..<3000 { folder.file("a rather long name so that the buffer fills up quickly, number \(i).txt") }
        #expect(Set(try read().keys) == Set(try FileManager.default.contentsOfDirectory(atPath: folder.path)))
    }

    @Test func namesOf255BytesWork() throws {
        let long = String(repeating: "x", count: 255)
        folder.file(long)
        #expect(try read()[long] != nil)
    }

    @Test func linksSayWhereTheyLead() throws {
        folder.folder("real")
        folder.file("file")
        folder.link("to-folder", to: "real")
        folder.link("to-file", to: "file")
        folder.link("broken", to: "nowhere")
        folder.link("circle", to: "circle")
        let all = try read()
        #expect(all["to-folder"]?.flags == [.link, .linkToFolder])
        #expect(all["to-folder"]?.opensAsFolder == true)
        #expect(all["to-file"]?.flags == .link)
        #expect(all["broken"]?.flags == [.link, .brokenLink])
        #expect(all["circle"]?.flags == [.link, .brokenLink])
    }

    @Test func hiddenIsADotOrTheMark() throws {
        folder.file(".dot")
        folder.file("marked")
        folder.hide("marked")
        folder.file("plain")
        let all = try read()
        #expect(all[".dot"]!.flags.contains(.hidden))
        #expect(all["marked"]!.flags.contains(.hidden))
        #expect(!all["plain"]!.flags.contains(.hidden))
    }

    @Test func programsPipesAndPackages() throws {
        folder.file("run")
        folder.mode("run", 0o755)
        folder.pipe("pipe")
        folder.folder("Some.app")
        folder.folder("version 1.2")
        let all = try read()
        #expect(all["run"]?.flags == .executable)
        #expect(all["pipe"]?.flags == .special)
        #expect(all["pipe"]?.isReadableFile == false)
        #expect(all["Some.app"]?.opensAsFolder == false)
        #expect(all["version 1.2"]?.opensAsFolder == true)
    }

    @Test func whatCannotBeReadIsAnErrorNotAnEmptyFolder() throws {
        folder.file("file")
        folder.folder("locked")
        folder.mode("locked", 0)
        defer { folder.mode("locked", 0o755) }
        #expect(throws: ReadError.missing) { try FolderReader.read(folder.path + "/gone") }
        #expect(throws: ReadError.notAFolder) { try FolderReader.read(folder.path + "/file") }
        #expect(throws: ReadError.noPermission) { try FolderReader.read(folder.path + "/locked") }
        folder.folder("empty")
        #expect(try FolderReader.read(folder.path + "/empty").count == 0)
    }

    @Test func aReadingCanBeStopped() throws {
        folder.file("a")
        #expect(throws: ReadError.stopped) { try FolderReader.read(folder.path) { _ in false } }
    }

    /// An access time changes when a file is opened and read; listing must leave it alone.
    @Test func readingAFolderOpensNoFile() throws {
        let path = folder.file("a.txt", "hello")
        var old = [timeval(tv_sec: 1_000_000, tv_usec: 0), timeval(tv_sec: 1_000_000, tv_usec: 0)]
        utimes(path, &old)
        _ = try read()
        var s = stat()
        stat(path, &s)
        #expect(s.st_atimespec.tv_sec == 1_000_000)
    }

    @Test func entriesStaySmall() { #expect(MemoryLayout<Entry>.stride == 40) }
}

@Suite struct KindTests {
    private func kind(_ name: String, _ flags: Entry.Flags = []) -> String {
        var l = Listing()
        var e = Entry()
        e.flags = flags
        l.append(e, name: name)
        return Kind.of(l, 0).name
    }
    @Test func kindsHaveShortNames() {
        #expect(kind("a.JPG") == "Image")
        #expect(kind("notes.md") == "Text")
        #expect(kind("main.ts") == "Code")
        #expect(kind("b", .folder) == "Folder")
        #expect(kind("b", [.link, .linkToFolder]) == "Link to Folder")
        #expect(kind("b", [.link, .brokenLink]) == "Broken Link")
        #expect(kind("Safari.app", [.folder, .package]) == "Application")
        #expect(kind("x.framework", .folder) == "Folder")
        #expect(kind("tool", .executable) == "Executable")
        #expect(kind("save.xyz") == "XYZ file")
        #expect(kind(".profile") == "File")
        #expect(kind("ends with.") == "File")
        #expect(kind("no. 12 of 2026") == "File")
    }
}

@Suite struct WatchingTests {
    let folder = TestFolder()

    @Test @MainActor func tellsOfChangesInTheFolderButNotDeeper() async throws {
        folder.folder("sub/deep")
        try await Task.sleep(for: .milliseconds(300))
        var calls = 0
        let watcher = FolderWatcher([folder.path], latency: 0.05) { calls += 1 }
        try await Task.sleep(for: .milliseconds(300))
        // When very much happens on the disk, macOS may say "look at everything", which counts as a change.
        var quiet = 0
        for n in 1...3 {
            calls = 0
            folder.file("sub/deep/x\(n)")
            try await Task.sleep(for: .milliseconds(500))
            if calls == 0 { quiet += 1 }
        }
        #expect(quiet > 0)
        calls = 0
        folder.file("new")
        for _ in 0..<40 where calls == 0 { try await Task.sleep(for: .milliseconds(50)) }
        #expect(calls > 0)
        withExtendedLifetime(watcher) {}
    }
}
