import Foundation
import TestFolders
import Testing
@testable import BrowserCore

@Suite struct OwnFilesTests {
    let folder = TestFolder()
    private func own() -> OwnFiles { OwnFiles(Surroundings(["HOME": folder.path])) }

    @Test func writesOnlyBelowItsTwoFolders() throws {
        let own = own()
        for file in [OwnFiles.File.config, .pins, .state] {
            try own.write(file, Data("x".utf8))
            #expect(own.read(file) == Data("x".utf8))
            #expect(own.path(file).hasPrefix(folder.path + "/.config/\(Product.command)/") || own.path(file).hasPrefix(folder.path + "/Library/Application Support/\(Product.name)/"))
        }
        #expect(Surroundings(["HOME": "/h", "XDG_CONFIG_HOME": "/x"]).configFile == "/x/\(Product.command)/config.toml")
        #expect(Surroundings(["HOME": "/h", "XDG_CONFIG_HOME": "relative"]).configFile == "/h/.config/\(Product.command)/config.toml")
    }
    @Test func neverTouchesSettingsThatAreThere() throws {
        folder.file(".config/\(Product.command)/config.toml", "mine")
        try own().createConfigIfMissing()
        #expect(own().read(.config) == Data("mine".utf8))
    }
    @Test func makesAStartingFile() throws {
        try own().createConfigIfMissing()
        #expect(own().read(.config) == Data(Guides.startingFile().utf8))
    }
    @Test func aLinkToAnotherFolderStaysALink() throws {
        folder.file("dotfiles/pins.txt", "old")
        folder.folder(".config/\(Product.command)")
        folder.link(".config/\(Product.command)/pins.txt", to: folder.path + "/dotfiles/pins.txt")
        try own().write(.pins, Data("new".utf8))
        #expect(folder.text("dotfiles/pins.txt") == "new")
        #expect((try? FileManager.default.destinationOfSymbolicLink(atPath: own().path(.pins))) != nil)
    }
}

/// Only the file worker can change files, and in it only the three files with the calls, the way to the Trash and the notes.
@Suite struct ReadOnlyTests {
    static let changing = [
        "removeItem", "moveItem", "copyItem", "trashItem", "replaceItem", "createFile(", "createDirectory", "createSymbolicLink", "linkItem", "setAttributes",
        "setResourceValue", ".write(to", "FileHandle(for", "O_WRONLY", "O_RDWR", "O_CREAT", "O_TRUNC", "unlink(", "rmdir(", "= rename(", "(rename(", "!rename(", "try rename(", "renameat", "renamex",
        "clonefile", "copyfile(", "mkdir(", "truncate(", "chmod(", "chown(", "chflags(", "setxattr", "removexattr", "utimes(", "fopen(", "recycle(", "performFileOperation",
        "OutputStream", "Process(", "posix_spawn", "exchangedata", "NSFileCoordinator", "symlink(", "symlinkat(", "writeBookmarkData", "acl_set_",
    ]
    /// The one file that writes the program's own files, and the two that start programs the user named.
    static let allowed = ["OwnFiles.swift": ["createDirectory", ".write(to"], "Terminal.swift": ["Process("], "Running.swift": ["Process("], "Snapshot.swift": [".write(to"],
                          "Hand.swift": ["O_WRONLY", "O_CREAT", "renameat", "clonefile", "setxattr", "removexattr"], "Copying.swift": ["O_RDWR", "O_CREAT", "clonefile", "copyfile(", "chmod(", "chflags(", "symlink(", "symlinkat(", "truncate("],
                          "Loosening.swift": ["acl_set_"],
                          // The helper of the administrator, which is no part of the program.
                          "AdminHelper.swift": ["renameat", "unlink(", "chflags("],
                          "Tidying.swift": ["symlinkat(", "writeBookmarkData"],
                          "Writing.swift": ["O_WRONLY", "O_CREAT", "chmod(", "truncate(", "setxattr"], "TrashCan.swift": ["trashItem"], "Journal.swift": ["truncate(", "createDirectory", "O_WRONLY", "O_RDWR", "O_CREAT", "unlink("],
                          // Not in the program that people get, see below.
                          "MeasureCopy.swift": ["createDirectory"]]

    /// Pictures of the window are for making the program. The one that people get can't write them.
    @Test func picturesOnlyInADebugBuildAndNeverOverAFile() throws {
        let text = try #require(repository("Sources/Browser/Snapshot.swift"))
        #expect(text.hasPrefix("#if DEBUG\n") && text.hasSuffix("#endif\n") && text.contains(".withoutOverwriting"))
        #expect(text.components(separatedBy: "#endif").count == 2)
    }

    @Test func measuringIsOnlyInABuildMadeForIt() throws {
        for name in ["MeasureCopy", "Trial"] {
            let text = try #require(repository("Sources/Browser/\(name).swift")).split(separator: "\n").filter { !$0.hasPrefix("//") }
            #expect(text.first == "#if MEASURING" && text.last == "#endif" && text.filter { $0 == "#endif" }.count == 1)
        }
    }

    @Test func noPartOfTheProgramCanChangeAFile() throws {
        let sources = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Sources")
        let files = try #require(FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil)).compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" }
        #expect(files.count > 15)
        for file in files {
            let text = try String(contentsOf: file, encoding: .utf8)
            for word in Self.changing where text.contains(word) {
                #expect(Self.allowed[file.lastPathComponent]?.contains(word) == true, "\(file.lastPathComponent) has \(word)")
            }
        }
    }
}
