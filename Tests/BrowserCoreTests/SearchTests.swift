import Foundation
import TestFolders
import Testing
@testable import BrowserCore

@Suite struct SearchTests {
    let folder = TestFolder()
    private func found(_ words: String, _ options: TreeSearch.Options = .init()) -> [String] {
        let r = TreeSearch.run(folder.path, NameTest(words: words), options)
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
        let r = TreeSearch.run(folder.path, NameTest(words: "x"))
        #expect(r.found.count == 1 && r.refused == 1)
    }
    @Test func stopsWhenToldAndAtTheLimit() {
        for i in 0..<20 { folder.file("d\(i)/x") }
        var asked = 0
        let r = TreeSearch.run(folder.path, NameTest(words: "x"), goOn: { asked += 1; return asked < 6 })
        #expect(r.found.count < 5)
        let l = TreeSearch.run(folder.path, NameTest(words: "x"), .init(limit: 5))
        #expect(l.reachedLimit && l.found.count == 5)
    }
    @Test func aLinkCanBeTheStart() {
        folder.file("real/deep/x")
        folder.link("link", to: "real")
        let r = TreeSearch.run(folder.path + "/link", NameTest(words: "x"))
        #expect((0..<r.found.count).map(r.found.relativePath) == ["deep/x"])
    }
}
