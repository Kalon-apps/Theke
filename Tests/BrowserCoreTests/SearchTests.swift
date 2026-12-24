import Darwin
import Foundation
import TestFolders
import Testing
@testable import BrowserCore

@Suite struct SearchTests {
    let folder = TestFolder()
    private func found(_ words: String, _ options: TreeSearch.Options = .init()) -> [String] {
        let r = TreeSearch.run(folder.path, Query(words), options)
        return (0..<r.found.count).map(r.found.relativePath)
    }

    @Test func findsNamesAtEveryDepthNearOnesFirst() {
        folder.file("one/two/three/plan.txt")
        folder.file("Plan B.md")
        folder.folder("one/plans")
        folder.file("one/other")
        #expect(found("plan") == ["Plan B.md", "one/plans", "one/two/three/plan.txt"])
        #expect(found("b plan") == ["Plan B.md"])
        #expect(found("three/plan") == [])
    }
    @Test func doesNotFollowLinks() {
        folder.file("real/x")
        folder.link("real/up", to: "..")
        folder.link("again", to: "real")
        #expect(found("x") == ["real/x"])
    }
    @Test func hiddenFoldersOnlyWhenShown() {
        folder.file(".git/x")
        folder.file("Library/Containers/other/x")
        folder.file("Some.app/x")
        #expect(found("x") == [])
        #expect(found("x", .init(showHidden: true)) == [".git/x"])
    }
    @Test func aLockedFolderIsCountedAndPassedOver() {
        folder.file("a/x")
        folder.file("locked/x")
        folder.mode("locked", 0)
        defer { folder.mode("locked", 0o755) }
        let r = TreeSearch.run(folder.path, Query("x"))
        #expect(r.found.count == 1 && r.refused == 1)
    }
    @Test func stopsWhenToldAndAtTheLimit() {
        for i in 0..<20 { folder.file("d\(i)/x") }
        let lock = NSLock()
        nonisolated(unsafe) var asked = 0
        let r = TreeSearch.run(folder.path, Query("x"), goOn: { lock.lock(); defer { lock.unlock() }; asked += 1; return asked < 6 })
        #expect(r.found.count < 5)
        let l = TreeSearch.run(folder.path, Query("x"), .init(limit: 5))
        #expect(l.reachedLimit && l.found.count == 5)
    }
    @Test func aLinkCanBeTheStart() {
        folder.file("real/deep/x")
        folder.link("link", to: "real")
        let r = TreeSearch.run(folder.path + "/link", Query("x"))
        #expect((0..<r.found.count).map(r.found.relativePath) == ["deep/x"])
    }
    /// Several folders are read at once; the finds come in the order of the levels all the same, each time the same.
    @Test func manyFoldersKeepTheirOrder() {
        for i in 0..<150 { folder.file("d\(i)/x \(i)"); folder.file("d\(i)/below/deep x") }
        let first = found("x")
        #expect(first.count == 300 && first.prefix(150).allSatisfy { !$0.contains("below") } && first.suffix(150).allSatisfy { $0.contains("below") })
        #expect(first.prefix(150).map { $0.split(separator: "/")[0] } == first.suffix(150).map { $0.split(separator: "/")[0] })
        for _ in 0..<5 { #expect(found("x") == first) }
        #expect(found("x", .init(limit: 40)) == Array(first.prefix(40)))
    }
    /// Names as people really have them.
    @Test func allKindsOfNames() {
        let names = ["Ünï/Käse.txt", "cafe\u{301}.md", "ΑΘΗΝΑ.txt", "Москва.doc", "party \u{1F389}.png", "two  spaces.txt", "a.b.c.tar.gz", "line\nbreak.txt", "-minus", "100%.txt", "[x].txt", "*star", "日本語.pdf", "Straße.txt", " leading"]
        for name in names { folder.file("n/" + name) }
        for (words, name) in [("käse", "Ünï/Käse.txt"), ("kase", "Ünï/Käse.txt"), ("ka\u{308}se", "Ünï/Käse.txt"), ("CAFÉ", "cafe\u{301}.md"), ("cafe", "cafe\u{301}.md"), ("αθηνα", "ΑΘΗΝΑ.txt"), ("Αθήνα", "ΑΘΗΝΑ.txt"),
                              ("москва", "Москва.doc"), ("\u{1F389}", "party \u{1F389}.png"), ("spaces two", "two  spaces.txt"), (".tar.", "a.b.c.tar.gz"), ("line break", "line\nbreak.txt"), ("-min", "-minus"),
                              ("100%", "100%.txt"), ("[x]", "[x].txt"), ("*st", "*star"), ("本", "日本語.pdf"), ("straße", "Straße.txt"), ("strasse", "Straße.txt"), ("leading", " leading")] {
            let r = found(words)
            #expect(r.map { $0.precomposedStringWithCanonicalMapping } == ["n/" + name.precomposedStringWithCanonicalMapping], "\(words): \(r)")
        }
    }
    /// Folders that macOS hides by a mark and not by a dot in front.
    @Test func hiddenByAMark() {
        folder.file("quiet/x"); folder.file("loud/x"); folder.file("loud/x hidden")
        chflags(folder.path + "/quiet", UInt32(UF_HIDDEN)); chflags(folder.path + "/loud/x hidden", UInt32(UF_HIDDEN))
        #expect(found("x") == ["loud/x"] && found("quiet") == [] && found("size:<1gb x") == found("x") && found("x", .init(showHidden: true)).count == 3)
    }
    /// With and without the quick look at the names: the same finds.
    @Test func theQuickWayFindsTheSame() {
        for i in 0..<200 { folder.file(["a", "a/b", "c.app/in", "c", ".h", "Library/Containers/z"][i % 6] + "/\(i % 7 == 0 ? "plan" : "other") \(i)", "text") }
        for hidden in [false, true] {
            let names = found("plan", .init(showHidden: hidden))
            #expect(names == found("plan size:>1", .init(showHidden: hidden)) && Set(names) == Set(found("", .init(showHidden: hidden)).filter { $0.contains("plan") }) && names.count > 5, "\(names.count)")
        }
    }
    @Test func veryDeepFolders() {
        // Deeper than a path may be long.
        folder.folder("deep")
        var here = open(folder.path + "/deep", O_RDONLY)
        for _ in 0..<300 { mkdirat(here, "folder", 0o755); let next = openat(here, "folder", O_RDONLY); close(here); here = next }
        close(openat(here, "needle", O_CREAT | O_WRONLY, 0o644)); close(here)
        folder.file("needle near")
        let r = TreeSearch.run(folder.path, Query("needle"))
        #expect((0..<r.found.count).map(r.found.name).first == "needle near")
        #expect(r.found.count == 2 || r.refused == 1, "what can't be read is counted: \(r.found.count) \(r.refused)")
        // Taken away from below, because its path is too long for others too.
        var all = [open(folder.path + "/deep", O_RDONLY)]
        while case let next = openat(all.last!, "folder", O_RDONLY), next >= 0 { all.append(next) }
        unlinkat(all.last!, "needle", 0)
        for folder in all.reversed() { unlinkat(folder, "folder", AT_REMOVEDIR); close(folder) }
    }
}
