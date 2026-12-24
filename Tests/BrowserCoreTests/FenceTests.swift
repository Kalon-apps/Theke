import Foundation
import TestFolders
import Testing
@testable import BrowserCore

/// No test may read a real folder.
@Suite struct FenceTests {
    @Test func whatLeadsOutIsFound() {
        let folder = TestFolder()
        folder.folder("root/in")
        folder.link("root/out", to: folder.path)
        folder.link("root/way", to: folder.path + "/root/in")
        let root = folder.path + "/root"
        for path in ["", "/in", "/way", "/in/nothing/there", "/way/nothing", "/in/../in"] { #expect(Fence.holds(root + path, root), "\(path)") }
        for path in [folder.path, root + "/out", root + "/out/x", root + "/..", root + "/../x", root + "x", "/", "/usr", "/Users"] { #expect(!Fence.holds(path, root), "\(path)") }
    }
    @Test func itStandsWhileTestsRun() throws {
        let root = try #require(Fence.root)
        #expect(Fence.holds(TestFolder().path, root) && !Fence.holds("/usr", root) && !Fence.holds(NSHomeDirectory(), root))
    }
    /// Whatever opens something by its path asks first.
    @Test func everyWayToTheDiskIsFenced() throws {
        let sources = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Sources")
        // Those with "own" read only the program's files in the Home they were given, which is checked when it is given.
        let known = ["AskDisk.swift", "FolderReader.swift", "TreeSearch.swift", "Places.swift", "Fence.swift", "PreviewLoader.swift", "Inside.swift", "OwnFiles.swift", "FolderWatcher.swift", "App.swift", "Check.swift", "Terminal.swift", "Kalon.swift", "Tags.swift", "FileInfo.swift", "TreeSize.swift", "TextSearch.swift", "AskedColumns.swift", "MeasureCopy.swift"]
        let words = ["stat(", "realpath(", "Darwin.open(", " open(path", "opendir(", "contents(atPath", "fileExists(", "contentsOfDirectory", "Data(contentsOf", "String(contentsOf", "CGImageSourceCreateWithURL", "CGPDFDocument(URL", "FSEventStreamCreate(", "enumerator(at", "getxattr(", "getattrlist("]
        for module in ["BrowserCore", "Browser"] {
            for file in try FileManager.default.contentsOfDirectory(at: sources.appendingPathComponent(module), includingPropertiesForKeys: nil) where !known.contains(file.lastPathComponent) {
                let text = try String(contentsOf: file, encoding: .utf8)
                for word in words where text.contains(word) { Issue.record("\(file.lastPathComponent) has \(word): ask Fence.check first") }
            }
        }
    }
}
