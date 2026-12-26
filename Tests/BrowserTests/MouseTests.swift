import AppKit
import BrowserCore
import TestFolders
import Testing
@testable import Browser

/// Mouse buttons as macOS sends them, given to the window itself. Nothing goes to the rest of the system.
@Suite(.serialized) @MainActor struct CommandPressTests {
    @Test(arguments: [Command.view_list, .view_grid]) func commandHeldTheWholeSelectionIsDraggedAndAClickStillTakesOneOut(view: Command) async throws {
        let s = await Stage.changing(at: "Downloads", vim: false)
        s.window.run(view); await s.settle()
        let rows = try #require(s.window.active)
        let event = try #require(NSEvent.mouseEvent(with: .leftMouseDragged, location: .zero, modifierFlags: .command, timestamp: 0, windowNumber: s.window.window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        s.window.rows(rows, pressed: 0, [])
        s.window.rows(rows, released: 0, [])
        s.window.rows(rows, pressed: 1, .command)
        s.window.rows(rows, released: 1, .command)
        let both = s.selected
        #expect(both.count == 2)
        s.window.rows(rows, pressed: 1, .command)
        s.window.rows(rows, drag: 1, event)
        #expect(s.selected == both, "the drag takes all of them")
        // Without a drag, the click takes the item out, when the button is let go.
        s.window.rows(rows, pressed: 1, .command)
        s.window.rows(rows, released: 1, .command)
        #expect(s.selected == [both[0]])
    }
}

@Suite(.serialized) @MainActor struct MouseTests {
    /// A mouse button at a point of a view. Two buttons at the side of a mouse are 3 and 4, the wheel is 2.
    private func event(_ kind: NSEvent.EventType, _ at: CGPoint, in view: NSView, button: Int = 0) throws -> NSEvent {
        let place = view.convert(at, to: nil)
        guard button > 0 else { return try #require(NSEvent.mouseEvent(with: kind, location: place, modifierFlags: [], timestamp: 0, windowNumber: view.window?.windowNumber ?? 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)) }
        let made = try #require(CGEvent(mouseEventSource: nil, mouseType: kind == .otherMouseDown ? .otherMouseDown : .otherMouseUp, mouseCursorPosition: .zero, mouseButton: CGMouseButton(rawValue: UInt32(button))!))
        made.setIntegerValueField(.mouseEventButtonNumber, value: Int64(button))
        return MovedEvent.at(place, try #require(NSEvent(cgEvent: made)))
    }

    @Test func theButtonsAtTheSideGoBackAndForward() async throws {
        let s = await Stage(.ordinary(), at: "Documents", vim: false)
        await s.press("cmd+shift+h")
        s.window.window.sendEvent(try event(.otherMouseDown, .zero, in: s.window.list, button: 3)); await s.settle()
        #expect(s.folder == "/Documents")
        s.window.window.sendEvent(try event(.otherMouseDown, .zero, in: s.window.list, button: 4)); await s.settle()
        #expect(s.folder == "")
    }
    @Test func theWheelOpensATabAndClosesOne() async throws {
        let s = await Stage(.ordinary(), config: "[general]\nnew_tab_in_front = false\n", vim: false), list = s.window.list
        let row = list.rect(try #require(s.rows.firstIndex(of: "Downloads")))
        list.otherMouseUp(with: try event(.otherMouseUp, CGPoint(x: row.midX, y: row.midY), in: list, button: 2)); await s.settle()
        #expect(s.window.panes.count == 2 && s.folder == "", "it opens behind")
        let tabs = s.window.tabs, tab = tabs.zones[1].rect
        #expect(tabs.items[1].title == "Downloads")
        tabs.otherMouseUp(with: try event(.otherMouseUp, CGPoint(x: tab.midX, y: tab.midY), in: tabs, button: 2)); await s.settle()
        #expect(s.window.panes.count == 1 && s.folder == "")
    }
    @Test func aTabIsDraggedToAnotherPlace() async throws {
        let s = await Stage(.ordinary(), vim: false)
        for key in ["cmd+shift+o", "cmd+alt+l"] { await s.press("cmd+t " + key) }
        let tabs = s.window.tabs, last = tabs.zones[2].rect, first = tabs.zones[0].rect
        #expect(tabs.items.map(\.title) == ["Home", "Documents", "Downloads"])
        tabs.mouseDown(with: try event(.leftMouseDown, CGPoint(x: last.midX, y: last.midY), in: tabs))
        for x in stride(from: last.midX, through: first.minX + 4, by: -8) { tabs.mouseDragged(with: try event(.leftMouseDragged, CGPoint(x: x, y: last.midY), in: tabs)) }
        tabs.mouseUp(with: try event(.leftMouseUp, CGPoint(x: first.minX + 4, y: last.midY), in: tabs)); await s.settle()
        #expect(tabs.items.map(\.title) == ["Downloads", "Home", "Documents"] && s.folder == "/Downloads" && tabs.front == 0)
    }
    @Test func aBoxDrawnBesideTheNamesSelects() async throws {
        let s = await Stage(.ordinary(), at: "Downloads", vim: false), list = s.window.list
        let end = list.rect(1), from = CGPoint(x: end.maxX - 4, y: list.rect(2).maxY + 60)
        list.mouseDown(with: try event(.leftMouseDown, from, in: list))
        list.mouseDragged(with: try event(.leftMouseDragged, CGPoint(x: end.midX, y: end.midY), in: list))
        list.mouseUp(with: try event(.leftMouseUp, CGPoint(x: end.midX, y: end.midY), in: list))
        #expect(s.selected == ["three.jpg", "two.zip"])
    }
}

/// An event made for the whole screen knows no place in a window, so the place is told by it itself.
private final class MovedEvent: NSEvent {
    private var place = NSPoint.zero, button = 0, sort = NSEvent.EventType.otherMouseUp
    static func at(_ place: NSPoint, _ event: NSEvent) -> NSEvent {
        let e = MovedEvent()
        e.place = place; e.button = event.buttonNumber; e.sort = event.type
        return e
    }
    override var locationInWindow: NSPoint { place }
    override var buttonNumber: Int { button }
    override var type: NSEvent.EventType { sort }
}
