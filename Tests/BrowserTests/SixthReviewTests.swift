import AppKit
import BrowserCore
import TestFolders
import Testing
@testable import Browser

/// What the sixth reviewer of changing files found: what is not selected any more is not meant any more.
@Suite(.serialized) @MainActor struct SixthReviewTests {
    private func stage() async -> Stage {
        let t = TestFolder()
        for n in ["a", "b", "c"] { t.file("D/" + n, n) }
        return await Stage.changing(t, at: "D", vim: false)
    }
    private func click(_ s: Stage, _ y: CGFloat, _ flags: NSEvent.ModifierFlags = []) async {
        let list = s.window.list, at = CGPoint(x: 60, y: y)
        func event(_ type: NSEvent.EventType) -> NSEvent {
            NSEvent.mouseEvent(with: type, location: list.convert(at, to: nil), modifierFlags: flags, timestamp: 0, windowNumber: list.window!.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
        }
        list.mouseDown(with: event(.leftMouseDown)); list.mouseUp(with: event(.leftMouseUp)); await s.settle()
    }
    @Test(arguments: [true, false]) func whatWasUnselectedIsLeftAlone(byEmptyArea: Bool) async {
        let s = await stage(), list = s.window.list
        await click(s, list.rect(1).midY)
        #expect(s.selected == ["b"])
        if byEmptyArea { await click(s, list.rect(2).maxY + 60) } else { await click(s, list.rect(1).midY, .command) }
        #expect(s.selected.isEmpty)
        for keys in ["cmd+backspace", "cmd+alt+backspace", "cmd+x", "cmd+d", "cmd+r"] {
            await s.press(keys)
            #expect(s.rows == ["a", "b", "c"] && s.window.question == nil && s.window.renaming == nil && s.status == "Nothing is selected", "\(keys): \(s.status)")
        }
        // Return shows first what it would open.
        await s.press("return")
        #expect(s.selected == ["b"] && s.outside.notes.filter { $0.hasPrefix("open") }.isEmpty)
        await s.press("cmd+backspace")
        #expect(s.rows == ["a", "c"])
    }
    @Test(.enabled(if: SmallDisk.areWanted)) func droppedOnALinkToAnotherDiskItIsCopied() async {
        let t = TestFolder(), disk = await SmallDisk.made(in: t, "APFS")
        defer { disk.takeAway(force: true) }
        for n in ["a", "b", "c"] { t.file("D/" + n, n) }
        t.folder("E"); t.link("D/stick", to: disk.path); t.link("D/near", to: t.path + "/E")
        let s = await Stage.changing(t, at: "D", vim: false)
        for (name, goal, mask) in [("a", "stick", [.copy, .move]), ("b", "near", [.copy, .move]), ("c", "stick", .move)] as [(String, String, NSDragOperation)] {
            #expect(s.window.dropped([t.path + ("/D/" + name)], on: t.path + ("/D/" + goal), mask)); await s.settle()
        }
        #expect(s.has("D/a") && s.has("disk/a") && !s.has("D/b") && s.has("E/b") && !s.has("D/c") && s.has("disk/c"), "\(s.rows) \(s.status)")
    }
    @Test func anArrowGoesOnFromTheSamePlace() async {
        let s = await stage(), list = s.window.list
        await click(s, list.rect(1).midY); await click(s, list.rect(2).maxY + 60)
        await s.press("down")
        #expect(s.selected == ["c"])
    }
}
