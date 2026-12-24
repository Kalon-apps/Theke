import Darwin
import Foundation
import TestFolders
import Testing
@testable import BrowserCore

@Suite struct FileInfoTests {
    private func tag(_ path: String, _ tags: [String]) {
        let data = try! PropertyListSerialization.data(fromPropertyList: tags, format: .binary, options: 0)
        _ = data.withUnsafeBytes { setxattr(path, "com.apple.metadata:_kMDItemUserTags", $0.baseAddress, data.count, 0, XATTR_NOFOLLOW) }
    }

    @Test func tagsAreReadAsTheFinderWritesThem() {
        let t = TestFolder(), file = t.file("a", "a")
        #expect(Tag.of(file).isEmpty && Tag.of(t.path + "/nothing").isEmpty)
        tag(file, ["Red\n6", "Work\n0", "Old", "Odd\n99", "Two\nlines\n3"])
        #expect(Tag.of(file).map(\.name) == ["Red", "Work", "Old", "Odd", "Two"] && Tag.of(file).map(\.color) == [.red, .none, .none, .none, .none])
        #expect(Tag("Red", .red).written == "Red\n6" && Tag.usual.map(\.name) == ["Red", "Orange", "Yellow", "Green", "Blue", "Purple", "Gray"])
        // Not what the link leads to.
        t.link("link", to: "a")
        #expect(Tag.of(t.path + "/link").isEmpty)
    }
    @Test func oneFile() throws {
        let t = TestFolder(), file = t.file("a", "hello", changed: 1000)
        chmod(file, 0o640)
        let i = try #require(FileInfo([file]))
        #expect(i.files == 1 && i.bytes == 5 && i.changed == 1000 && i.created > 0 && i.added > 1_700_000_000 && i.opened == 0 && i.isMine && i.hasContent && i.goal == nil)
        #expect(i.owner == NSUserName() && i.group?.isEmpty == false && i.locked == .none)
        #expect([0o400, 0o200, 0o100, 0o040, 0o020, 0o004].map { i.has($0) } == [.all, .all, .none, .all, .none, .none])
        var opened = (Int(2000), Int(0))
        setxattr(file, "com.apple.lastuseddate#PS", &opened, 16, 0, 0)
        #expect(FileInfo([file])?.opened == 2000)
    }
    @Test func severalTogether() throws {
        let t = TestFolder(), a = t.file("a", "hello"), b = t.file("b", "you"), c = t.folder("c")
        t.link("d", to: "a")
        chmod(a, 0o644); chmod(b, 0o600); chmod(c, 0o755); chflags(b, UInt32(UF_IMMUTABLE))
        defer { chflags(b, 0) }
        tag(a, ["Red\n6", "Work\n0"]); tag(c, ["Red\n6"])
        let i = try #require(FileInfo([a, b, c, t.path + "/d", t.path + "/gone"]))
        #expect(i.count == 4 && i.files == 2 && i.folders == 1 && i.links == 1 && i.bytes == 8)
        #expect(i.has(0o400) == .all && i.has(0o004) == .some && i.has(0o002) == .none && i.locked == .some)
        #expect(i.tags.map(\.tag.name) == ["Red", "Work"] && i.tags.allSatisfy { $0.howMany == .some })
        #expect(FileInfo([a, c])?.tags.map(\.howMany) == [.all, .some])
        #expect(FileInfo([a], goOn: { false }) == nil)
    }
    @Test func aLinkIsNotFollowed() throws {
        let t = TestFolder(); t.file("goal", "hello"); t.link("link", to: "goal")
        let i = try #require(FileInfo([t.path + "/link"]))
        #expect(i.links == 1 && i.goal == "goal" && !i.hasPermissions && !i.hasContent && i.bytes == 0)
    }

    @Test func checksums() throws {
        let t = TestFolder(), abc = t.file("abc", "abc"), known = "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
        #expect(Checksum.of(abc) == known && Checksum.of(t.file("empty", "")) == "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855")
        // Longer than one piece.
        try Data(repeating: 7, count: 3_000_001).write(to: URL(fileURLWithPath: t.path + "/big"))
        var parts: [Double] = []
        #expect(Checksum.of(t.path + "/big", progress: { parts.append($0) })?.count == 64 && parts.count == 3 && parts.last == 1)
        #expect(Checksum.of(t.path + "/big", goOn: { false }) == nil && Checksum.of(t.path) == nil && Checksum.of(t.path + "/gone") == nil)
        #expect(Checksum.isNamed(known, in: "SHA256 (abc) = \(known.uppercased())\n") == true)
        #expect(Checksum.isNamed(known, in: String(repeating: "a", count: 64)) == false && Checksum.isNamed(known, in: "hello " + known.dropLast()) == nil)
    }

    @Test func sizesOfFolders() {
        let t = TestFolder()
        t.file("in/a", "12345"); t.file("in/deep/er/b", "123"); t.file("in/.hidden", "1"); t.file("in/Tool.app/Contents/x", "12"); t.link("in/up", to: ".."); t.file("out", "1234567")
        #expect(TreeSize.of(t.path + "/in") == TreeSize(bytes: 11, items: 9))
        #expect(TreeSize.of(t.path + "/in", mayLook: { !$0.hasSuffix("/deep") }) == TreeSize(bytes: 8, items: 7, leftOut: 1))
        #expect(TreeSize.of(t.path + "/in", mayLook: { _ in false }) == TreeSize(leftOut: 1))
        #expect(TreeSize.of(t.path + "/gone") == TreeSize(leftOut: 1) && TreeSize.of(t.path + "/in", goOn: { false }) == nil)
        chmod(t.path + "/in/deep", 0)
        defer { chmod(t.path + "/in/deep", 0o755) }
        #expect(TreeSize.of(t.path + "/in") == TreeSize(bytes: 8, items: 7, leftOut: 1))
        var asked = 0, sums: [Int64] = []
        #expect(TreeSize.of(t.path + "/in", goOn: { asked += 1; return asked < 4 }, progress: { sums.append($0.bytes) }) == nil)
    }
}
