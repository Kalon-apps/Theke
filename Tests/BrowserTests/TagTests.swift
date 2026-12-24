import AppKit
import BrowserCore
import TestFolders
import Testing
@testable import Browser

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
}
