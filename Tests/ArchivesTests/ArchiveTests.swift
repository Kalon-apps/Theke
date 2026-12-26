import Darwin
import Foundation
import TestFolders
import Testing
@testable import Archives

/// Reading and writing archives as streams of bytes, without any file being made from them.
@Suite struct ArchiveTests {
    let folder = TestFolder()

    private func all(_ data: Data, name: String = "x.zip", password: String? = nil) throws -> [(item: ArchiveReader.Item, text: String)] {
        let path = folder.data("in-" + UUID().uuidString, data), file = open(path, O_RDONLY)
        defer { close(file) }
        let reader = try ArchiveReader(file, name: name, password: password)
        var all: [(ArchiveReader.Item, String)] = []
        while let item = try reader.next() {
            var bytes: [UInt8] = []
            try reader.read { bytes += $0; #expect($1 >= 0) }
            all.append((item, String(decoding: bytes, as: UTF8.self)))
        }
        return all
    }
    private func trouble(_ data: Data, name: String = "x.zip", password: String? = nil) -> ArchiveTrouble? {
        do { _ = try all(data, name: name, password: password); return nil } catch { return error as? ArchiveTrouble }
    }
    static func made(isZip: Bool, _ packing: ArchiveWriter.Packing) throws -> Data {
        var out = Data()
        let writer = try ArchiveWriter(isZip: isZip, packing: packing) { out.append(contentsOf: $0) }
        let day = timespec(tv_sec: 1_600_000_000, tv_nsec: 123_456_789)
        try writer.add("Bücher ß 日本/", .folder, mode: 0o750, modified: day, created: day)
        for (name, text) in [("a.txt", "hello"), ("empty", ""), ("long", String(repeating: "0123456789", count: 50_000))] {
            try writer.add("Bücher ß 日本/" + name, .file, size: Int64(text.utf8.count), mode: 0o640, modified: day, created: timespec(tv_sec: 1_500_000_000, tv_nsec: 0))
            try Array(text.utf8).withUnsafeBytes(writer.data)
        }
        try writer.add("Bücher ß 日本/link", .link("../ä"), mode: 0o755, modified: day, created: day)
        try writer.close()
        return out
    }

    @Test(arguments: [(true, ArchiveWriter.Packing.none), (false, .none), (false, .gzip), (false, .xz)]) func whatIsWrittenIsReadAgain(isZip: Bool, packing: ArchiveWriter.Packing) throws {
        let all = try all(ArchiveTests.made(isZip: isZip, packing), name: "x.tar")
        #expect(all.map(\.item.path) == ["Bücher ß 日本/", "Bücher ß 日本/a.txt", "Bücher ß 日本/empty", "Bücher ß 日本/long", "Bücher ß 日本/link"])
        #expect(all.map(\.item.kind) == [.folder, .file, .file, .file, .link("../ä")])
        #expect(all.map(\.item.mode) == [0o750, 0o640, 0o640, 0o640, 0o755])
        #expect(all.map(\.item.size) == [0, 5, 0, 500_000, 0])
        #expect(all.allSatisfy { $0.item.modified?.tv_sec == 1_600_000_000 && $0.item.modified?.tv_nsec == (isZip ? 0 : 123_456_789) })
        #expect(isZip || all[1].item.created?.tv_sec == 1_500_000_000)
        #expect(all[1].text == "hello" && all[3].text.count == 500_000)
    }

    /// The programs of macOS and of others read what is written here.
    @Test func otherProgramsReadIt() throws {
        folder.data("a.zip", try ArchiveTests.made(isZip: true, .none))
        #expect(runTool("/usr/bin/unzip", ["-t", "a.zip"], in: folder.path).contains("No errors detected"))
        for (name, packing) in [("a.tar", ArchiveWriter.Packing.none), ("a.tar.gz", .gzip), ("a.tar.xz", .xz)] {
            folder.data(name, try ArchiveTests.made(isZip: false, packing))
            #expect(runTool("/usr/bin/bsdtar", ["-tf", name], in: folder.path).split(separator: "\n").count == 5)
        }
        runTool("/usr/bin/ditto", ["-x", "-k", "a.zip", "out"], in: folder.path)
        #expect(folder.text("out/Bücher ß 日本/a.txt") == "hello")
    }

    @Test(arguments: ["zip", "7zip", "cpio", "newc", "iso9660", "xar", "ustar", "ar"]) func manyKindsAreRead(kind: String) throws {
        folder.file("src/a.txt", "hello"); folder.file("src/dir/b.txt", "world")
        let names = kind == "ar" ? ["a.txt"] : ["a.txt", "dir"]
        runTool("/usr/bin/bsdtar", ["--no-mac-metadata", "--format", kind, "-cf", "../x", "-C", folder.path + "/src"] + names, in: folder.path + "/src")
        let all = try all(try Data(contentsOf: URL(fileURLWithPath: folder.path + "/x"))).filter { $0.item.kind == .file }
        #expect(all.map(\.text).sorted() == (kind == "ar" ? ["hello"] : ["hello", "world"]))
    }
    @Test(arguments: ["gzip", "bzip2", "xz", "lzma", "compress", "lzip"]) func everyWayOfPackingIsRead(way: String) throws {
        folder.file("a.txt", String(repeating: "hello ", count: 10_000))
        runTool("/usr/bin/bsdtar", ["--no-mac-metadata", "--" + way, "-cf", "x", "a.txt"], in: folder.path)
        #expect(try all(Data(contentsOf: URL(fileURLWithPath: folder.path + "/x")), name: "x.tar").map(\.text) == [String(repeating: "hello ", count: 10_000)])
    }

    /// Only one file, packed: it comes out under the name without the last ending.
    @Test func aSingleFile() throws {
        folder.file("notes.txt", "hello\n")
        runTool("/usr/bin/gzip", ["-k", "notes.txt"], in: folder.path); runTool("/usr/bin/bzip2", ["-k", "notes.txt"], in: folder.path)
        for ending in ["gz", "bz2"] {
            let all = try all(Data(contentsOf: URL(fileURLWithPath: folder.path + "/notes.txt." + ending)), name: "notes.txt." + ending)
            #expect(all.map(\.item.path) == ["notes.txt"] && all.map(\.text) == ["hello\n"])
        }
        // It says that there is an archive in it, and there is none.
        #expect(trouble(try Data(contentsOf: URL(fileURLWithPath: folder.path + "/notes.txt.gz")), name: "notes.tar.gz") == .damaged)
        #expect(ArchiveReader.unpackedName(".gz") == ".gz" && ArchiveReader.unpackedName("a") == "a" && ArchiveReader.unpackedName("a.tgz") == nil)
    }

    @Test func whatIsNoArchive() throws {
        #expect(trouble(Data("just some words, long enough to look at".utf8)) == .noArchive)
        #expect(trouble(Data()) == .noArchive)
        #expect(trouble(Data([0x28, 0xb5, 0x2f, 0xfd, 4, 0, 0, 0, 0, 0])) == .unknownPacking)
    }
    /// A list of files that names others on this Mac would be read by libarchive as an archive with their content.
    @Test func noArchiveLeadsToOtherFiles() throws {
        let secret = folder.file("secret", "secret")
        #expect(trouble(Data("#mtree\nx type=file content=\(secret)\n".utf8)) == .noArchive)
    }

    @Test(arguments: ["ZipCrypto", "aes256"]) func aPasswordIsNeeded(way: String) throws {
        folder.file("a.txt", "hello")
        if way == "aes256" { runTool("/usr/bin/bsdtar", ["--no-mac-metadata", "--options", "zip:encryption=aes256", "--passphrase", "right", "--format", "zip", "-cf", "x.zip", "a.txt"], in: folder.path) } else { runTool("/usr/bin/zip", ["-q", "-P", "right", "x.zip", "a.txt"], in: folder.path) }
        let data = try Data(contentsOf: URL(fileURLWithPath: folder.path + "/x.zip"))
        #expect(trouble(data) == .needsPassword)
        for wrong in ["wrong", "other", "x"] { #expect(trouble(data, password: wrong) == .wrongPassword) }
        #expect(try all(data, password: "right").map(\.text) == ["hello"])
    }

    /// macOS decrypts zip only. Asking for a password that it can't use would call the right one wrong.
    @Test(arguments: [nil, "right"]) func anEncryptedRarIsNotAskedForAPassword(password: String?) {
        // The head of a rar 4 that says that its names are encrypted.
        let head: [UInt8] = [0x73, 0x80, 0x00, 13, 0, 0, 0, 0, 0, 0, 0], sum = MadeZip.sum(head)
        let rar = Data(Array("Rar!".utf8) + [0x1a, 0x07, 0x00, UInt8(sum & 0xff), UInt8(sum >> 8 & 0xff)] + head + [UInt8](repeating: 0x5a, count: 32))
        #expect(trouble(rar, password: password) == .unknownPacking)
    }

    @Test func aWrongSumIsDamage() throws {
        var zip = MadeZip()
        zip.add("a", "hello")
        #expect(trouble(zip.bytes) == nil)
        zip.files[0].sum = 1
        #expect(trouble(zip.bytes) == .damaged)
        zip.files[0].sum = nil; zip.files[0].size = 3
        #expect(trouble(zip.bytes) == .damaged)
    }
    /// One changed letter in a text would go by unseen without the sum at the end.
    @Test(arguments: [ArchiveWriter.Packing.gzip, .xz]) func everyDamageToWhatIsPackedIsFound(packing: ArchiveWriter.Packing) throws {
        let good = try ArchiveTests.made(isZip: false, packing), right = try all(good, name: "x.tar").map(\.text)
        for place in stride(from: 10, to: good.count - 1, by: max(1, good.count / 300)) {
            var bad = good
            bad[place] ^= 0x10
            // Either it is found, or it has changed nothing, as a letter in the head of gzip.
            if let all = try? all(bad, name: "x.tar") { #expect(all.map(\.text) == right, "byte \(place) of \(good.count)") }
            #expect(trouble(good.prefix(place), name: "x.tar") == .damaged, "cut after \(place)")
        }
    }

    @Test func namesOfOlderPrograms() {
        func read(_ bytes: [UInt8]) -> String { bytes.withUnsafeBufferPointer(OldNames.text) }
        #expect(read(Array("Größe".utf8)) == "Größe")
        #expect(read([0x47, 0x72, 0x94, 0xe1, 0x65]) == "Größe")
        #expect(read([0x47, 0x72, 0xf6, 0xdf, 0x65]) == "Größe")
        #expect(read([0x83, 0x65, 0x83, 0x58, 0x83, 0x67]) == "テスト")
        #expect(read([0xb2, 0xe2, 0xca, 0xd4]) == "测试")
        #expect(!read([0xff, 0xfe, 0x80]).isEmpty)
    }
    @Test func oldNamesInAZip() throws {
        var zip = MadeZip()
        zip.add(.init(name: Array("Gr".utf8) + [0x81, 0xe1] + Array("e.txt".utf8), content: [], mode: 0, isUTF8: false, isWindows: true))
        #expect(try all(zip.bytes).map(\.item.path) == ["Grüße.txt"])
    }

    @Test func marksThereAndBack() {
        let marks: [Marks.Mark] = [("com.apple.FinderInfo", [UInt8](repeating: 7, count: 32)), ("org.test.a", Array("hello".utf8)), ("x", []), ("org.test.long", [UInt8](repeating: 3, count: 5000)), ("com.apple.ResourceFork", [1, 2, 3])]
        let packed = Marks.pack(marks), back = Marks.unpack(packed)!
        #expect(Set(back.map(\.name)) == Set(marks.map(\.name)))
        for (name, value) in marks { #expect(back.first { $0.name == name }?.value == value) }
        #expect(Marks.unpack(Array("hello".utf8)) == nil && Marks.unpack([]) == nil)
        // Whatever stands in it, it is no reason to end.
        var dice = SystemRandomNumberGenerator()
        for _ in 0..<20_000 {
            var bad = packed
            for _ in 0..<Int.random(in: 1...4, using: &dice) { bad[Int.random(in: 0..<170, using: &dice)] = UInt8.random(in: 0...255, using: &dice) }
            _ = Marks.unpack(Bool.random(using: &dice) ? bad : Array(bad.prefix(Int.random(in: 0...bad.count, using: &dice))))
        }
    }

    /// Random damage to good archives of all kinds: something is read or it is said that it can't be, and it always ends.
    @Test(arguments: ["zip", "7zip", "cpio", "newc", "iso9660", "xar", "ustar", "pax"]) func damagedArchivesDoNoHarm(kind: String) throws {
        folder.file("src/a.txt", String(repeating: "hello ", count: 200)); folder.file("src/dir/b.txt", "world"); folder.link("src/link", to: "a.txt")
        runTool("/usr/bin/bsdtar", ["--format", kind, "-cf", "../x", "."], in: folder.path + "/src")
        let good = try Data(contentsOf: URL(fileURLWithPath: folder.path + "/x"))
        var dice = SystemRandomNumberGenerator()
        for _ in 0..<150 {
            var bad = good
            for _ in 0..<Int.random(in: 1...20, using: &dice) { bad[Int.random(in: 0..<bad.count, using: &dice)] = UInt8.random(in: 0...255, using: &dice) }
            if Int.random(in: 0..<4, using: &dice) == 0 { bad = bad.prefix(Int.random(in: 0..<bad.count, using: &dice)) }
            _ = try? all(bad)
        }
    }
    /// To show one file, nothing behind it is unpacked, also if there are versions of it.
    @Test func oneFileIsReadWithoutTheRest() throws {
        let t = TestFolder()
        var tar = MadeTar()
        tar.add("a", "one"); tar.add("b", "old"); tar.add("./b", "new"); tar.add("damaged", "x", size: 1 << 30)
        tar.isCut = true
        let file = open(t.data("x.tar", tar.whole), O_RDONLY)
        defer { close(file) }
        func read(_ path: String, _ older: Int) throws -> String? { try ArchiveContents.read(path, after: older, from: file, name: "x.tar", most: 100) { true }.map { String(decoding: $0, as: UTF8.self) } }
        #expect(try read("a", 0) == "one" && read("b", 0) == "old" && read("b", 1) == "new")
        #expect(throws: (any Error).self) { try read("b", 2) }
    }
    @Test func whoReadsCanEndIt() throws {
        struct Enough: Error {}
        let path = folder.data("x", try ArchiveTests.made(isZip: false, .gzip)), file = open(path, O_RDONLY)
        defer { close(file) }
        #expect(throws: Enough.self) { try ArchiveReader(file, name: "x") { _ in throw Enough() }.next() }
    }
}
