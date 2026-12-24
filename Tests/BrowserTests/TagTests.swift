import AppKit
import BrowserCore
import TestFolders
import Testing
@testable import Browser

private typealias Tag = BrowserCore.Tag

@Suite(.serialized) @MainActor struct TagTests {
    private func tags(_ s: Stage, _ name: String) -> [String] { Tag.of(s.home.path + "/Downloads/" + name).map(\.name) }
    private func line(_ s: Stage, _ title: String) -> Choice? { s.window.palette?.found.first { $0.title == title } }

    @Test func tagsAreSwitchedInAList() async {
        let s = await Stage.changing(at: "Downloads")
        await s.press("c t")
        #expect(s.window.palette?.found.map(\.title) == Tag.usual.map(\.name))
        await s.press("return")
        #expect(tags(s, "one.jpg") == ["Red"] && line(s, "Red")?.isOn == true && s.status == "Changed the tags of “one.jpg”")
        await s.press("b l u return")
        #expect(tags(s, "one.jpg") == ["Red", "Blue"] && s.window.palette?.found.count == 7, "the field is free for the next one")
        await s.press("r e d return escape")
        #expect(tags(s, "one.jpg") == ["Blue"] && s.window.palette == nil && s.selected == ["one.jpg"])
        await s.press("u")
        #expect(tags(s, "one.jpg") == ["Red", "Blue"])
    }
    @Test func aNewTag() async {
        let s = await Stage.changing(at: "Downloads")
        await s.press("c t W o r k")
        #expect(s.window.palette?.found.map(\.title).prefix(2) == ["New tag “Work”", "New tag “Work” in red"])
        s.picture("tags-new-dark")
        await s.press("down return")
        #expect(Tag.of(s.home.path + "/Downloads/one.jpg") == [Tag("Work", .red)] && line(s, "Work")?.isOn == true)
        // It is offered for the next file, and not made twice.
        await s.press("escape j c t w o r k")
        #expect(s.window.palette?.found.map(\.title) == ["Work"])
        await s.press("return")
        #expect(tags(s, "three.jpg") == ["Work"])
    }
    @Test(arguments: [true, false]) func severalAtOnce(dark: Bool) async {
        let s = await Stage.changing(at: "Downloads", dark: dark, vim: false)
        s.window.run(.edit_tags); await s.settle()
        await s.press("return escape cmd+a")
        s.window.run(.edit_tags); await s.settle()
        #expect(line(s, "Red")?.isOn == false && line(s, "Red")?.detail == "on some of them")
        await s.press("g r e e n return")
        s.picture("tags-" + (dark ? "dark" : "light"))
        #expect(["one.jpg", "three.jpg", "two.zip"].map { tags(s, $0) } == [["Red", "Green"], ["Green"], ["Green"]])
        await s.press("return")
        #expect(["one.jpg", "three.jpg", "two.zip"].allSatisfy { tags(s, $0).contains("Red") } && line(s, "Red")?.isOn == true)
        await s.press("return")
        #expect(["one.jpg", "three.jpg", "two.zip"].map { tags(s, $0) } == [["Green"], ["Green"], ["Green"]])
    }
    @Test func aLockedFileSaysWhy() async {
        let s = await Stage.changing(at: "Downloads"), file = s.home.path + "/Downloads/one.jpg"
        chflags(file, UInt32(UF_IMMUTABLE)); defer { chflags(file, 0) }
        await s.press("c t return")
        #expect(tags(s, "one.jpg").isEmpty && s.status.contains("it is locked"))
    }
    @Test func notUntilFilesMayBeChanged() async {
        let s = await Stage(.ordinary(), config: "[general]\nfile_changes = false\n", at: "Downloads")
        await s.press("c t")
        #expect(s.window.palette == nil)
    }

    // MARK: The dots beside the names

    /// As another program would do it.
    private func write(_ tags: [Tag], _ path: String) {
        let data = try! PropertyListSerialization.data(fromPropertyList: tags.map(\.written), format: .binary, options: 0)
        #expect(data.withUnsafeBytes { setxattr(path, "com.apple.metadata:_kMDItemUserTags", $0.baseAddress, $0.count, 0, 0) } == 0)
    }
    /// Draws, waits for the dots and draws them.
    private func draw(_ s: Stage, _ name: String = "") async {
        for _ in 0..<2 { _ = Snapshot.picture(of: s.window.window); await s.settle() }
        if !name.isEmpty { s.picture(name) }
    }
    private func many() -> TestFolder {
        let t = TestFolder.ordinary()
        for (name, tags) in [("Notes", [Tag("Blue", .blue)]), ("plan.txt", [Tag("Red", .red), Tag("Without"), Tag("Green", .green)]),
                             ("A long name of a file that will never fit into the room there is for the names in the list or in a column.txt", [Tag.Color.red, .orange, .yellow, .green].map { Tag("\($0)", $0) })] {
            if !FileManager.default.fileExists(atPath: t.path + "/Documents/" + name) { t.file("Documents/" + name) }
            write(tags, t.path + "/Documents/" + name)
        }
        return t
    }

    @Test(arguments: [true, false]) func dotsInEveryView(dark: Bool) async {
        let s = await Stage.changing(many(), at: "Documents", dark: dark, vim: false), way = dark ? "dark" : "light"
        for (command, name) in [(Command.view_list, "list"), (.view_columns, "columns"), (.view_grid, "grid")] {
            s.window.run(command); await s.settle()
            await draw(s, "dots-\(name)-\(way)")
            let dots = s.window.active?.dots
            #expect(dots?.known["plan.txt"] == [.red, .green] && dots?.known["Notes"] == [.blue], "a tag without a colour has no dot")
            #expect(dots?.known.values.contains([.orange, .yellow, .green]) == true, "the last three, as the Finder shows them")
        }
    }
    @Test func theDotsFollowChanges() async {
        let s = await Stage.changing(many(), at: "Documents"), file = s.home.path + "/Documents/plan.txt"
        await draw(s)
        await s.press("G c t return escape")
        #expect(s.selected == ["plan.txt"] && s.window.list.dots.known["plan.txt"] == [.green])
        await s.press("u")
        #expect(s.window.list.dots.known["plan.txt"] == [.red, .green])
        // Another program changes them; the folder has the same items as before.
        write([Tag("Purple", .purple)], file)
        s.pane.refresh(); await s.settle()
        #expect(s.window.list.dots.known["plan.txt"] == [.purple])
        // In another folder the same name is another file.
        try! FileManager.default.copyItem(atPath: file, toPath: s.home.path + "/Downloads/plan.txt")
        write([Tag("Gray", .gray)], s.home.path + "/Downloads/plan.txt")
        s.pane.go(s.home.path + "/Downloads"); await s.settle(); await draw(s)
        #expect(s.window.list.dots.known["plan.txt"] == [.gray])
    }
    /// A folder with thousands of files is not asked for all of their tags.
    @Test func onlyWhatIsDrawnIsRead() async {
        let t = TestFolder.ordinary()
        for i in 0..<3000 { t.file("Empty/\(i).txt") }
        let s = await Stage(t, at: "Empty"), list = s.window.list
        #expect(list.dots.known.isEmpty)
        await draw(s)
        #expect(!list.dots.known.isEmpty && list.dots.known.count <= list.rowsOnScreen + 3, "\(list.dots.known.count)")
        list.scrollTo(30_000); await draw(s)
        #expect(list.dots.known.count <= 2 * list.rowsOnScreen + 6)
        // After a while only the ones on the screen are looked at again.
        s.pane.refresh(); await s.settle()
        #expect(list.dots.known.count <= list.rowsOnScreen + 3)
    }
    /// macOS would ask the user about these, and nobody has gone there yet.
    @Test func noQuestionOfMacOS() async {
        let t = TestFolder.ordinary()
        write([Tag("Red", .red)], t.path + "/Documents")
        let s = await Stage(t)
        await draw(s)
        #expect(s.window.list.dots.known["Documents"] == [])
    }
}
