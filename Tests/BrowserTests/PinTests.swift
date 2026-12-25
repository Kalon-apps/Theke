import AppKit
import BrowserCore
import TestFolders
import Testing
@testable import Browser

/// Pins by dragging: folders into the sidebar, and pins into another order.
@Suite(.serialized) @MainActor struct PinTests {
    private let file = ".config/theke/pins.txt"
    private func stage(_ pins: String? = nil, dark: Bool = true) async -> Stage {
        let home = TestFolder.ordinary()
        home.folder("Work/Alpha"); home.folder("Work/Beta"); home.folder("Work/Tool.app")
        if let pins { home.file(file, pins) }
        return await Stage(home, dark: dark, vim: false)
    }
    private func row(_ s: Stage, _ name: String) -> CGRect { s.window.sidebar.zones.last { $0.name == name }!.rect }
    /// The paths that are pinned, below Home.
    private func pins(_ s: Stage) -> [String] { s.app.pins.places(home: s.home.path).map { String($0.path.dropFirst(s.home.path.count + 1)) } }
    /// Folders are told from files away from the main thread, so the pointer moves twice.
    private func drag(_ s: Stage, _ paths: [String], to point: NSPoint) async -> (NSDragOperation, FakeDrag) {
        let sidebar = s.window.sidebar, drag = FakeDrag(paths.map { s.home.path + "/" + $0 }).at(point, in: sidebar)
        _ = sidebar.draggingUpdated(drag)
        await s.settle()
        return (sidebar.draggingUpdated(drag), drag)
    }

    @Test func aFolderIsPinnedByDraggingItIn() async {
        let s = await stage()
        let trash = row(s, "Trash")
        let (operation, drag) = await drag(s, ["Work/Alpha"], to: NSPoint(x: 80, y: trash.maxY + 60))
        #expect(operation != [] && s.window.sidebar.slot?.y == trash.maxY + 5)
        #expect(s.window.sidebar.performDragOperation(drag))
        await s.settle()
        #expect(pins(s) == ["Work/Alpha"] && s.status == "“Alpha” pinned to the sidebar" && s.window.sidebar.slot == nil && s.has("Work/Alpha"))
    }
    @Test func theLineSaysWhereItGoesAndTheFileKeepsWhatWasWritten() async {
        let s = await stage("# work\n~/Work/Alpha | First\n\n# old\n~/Documents\n")
        let alpha = s.window.sidebar.rows.firstIndex { $0.section == .pins }!
        let first = s.window.sidebar.zones[alpha].rect
        #expect(s.window.sidebar.rows[alpha].place.title == "First")
        let (_, drag) = await drag(s, ["Work/Beta"], to: NSPoint(x: 80, y: first.maxY - 2))
        #expect(s.window.sidebar.slot?.before == s.home.path + "/Documents")
        s.picture("pin-line")
        #expect(s.window.sidebar.performDragOperation(drag))
        #expect(s.home.text(file) == "# work\n~/Work/Alpha | First\n\n# old\n~/Work/Beta\n~/Documents\n")
    }
    /// A file is not pinned, and a program is none of the folders: they go into the row, as before.
    @Test func onlyFoldersArePinned() async {
        let s = await stage("~/Work/Alpha\n")
        let pin = row(s, "Alpha")
        for paths in [["Downloads/one.jpg"], ["Work/Tool.app"], ["Work/Beta", "Downloads/one.jpg"]] {
            _ = await drag(s, paths, to: NSPoint(x: 80, y: pin.maxY + 20))
            #expect(s.window.sidebar.slot == nil, "\(paths)")
        }
    }
    @Test func theMiddleOfARowStillTakesWhatIsDropped() async {
        let s = await Stage.changing(at: "Documents", vim: false)
        s.home.folder("Work")
        _ = s.app.changePins { $0.put(s.home.path + "/Empty", before: nil, home: s.home.path) }
        let pin = row(s, "Empty"), sidebar = s.window.sidebar
        let drag = FakeDrag([s.home.path + "/Work"]).at(NSPoint(x: 80, y: pin.midY), in: sidebar)
        #expect(sidebar.draggingUpdated(drag) != [] && sidebar.slot == nil && sidebar.performDragOperation(drag))
        await s.settle()
        #expect(s.has("Empty/Work") && pins(s) == ["Empty"])
    }
    private func mouse(_ type: NSEvent.EventType, _ point: NSPoint, in s: Stage) -> NSEvent {
        NSEvent.mouseEvent(with: type, location: s.window.sidebar.convert(point, to: nil), modifierFlags: [], timestamp: 0, windowNumber: s.window.window.windowNumber,
                           context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
    }
    private func pull(_ s: Stage, _ name: String, to point: NSPoint) {
        let start = NSPoint(x: 80, y: row(s, name).midY), sidebar = s.window.sidebar
        sidebar.mouseDown(with: mouse(.leftMouseDown, start, in: s))
        sidebar.mouseDragged(with: mouse(.leftMouseDragged, point, in: s))
        s.picture("pin-moved")
        sidebar.mouseUp(with: mouse(.leftMouseUp, point, in: s))
    }
    @Test func pinsAreDraggedIntoAnotherOrder() async {
        let s = await stage("# mine\n~/Work/Alpha\n~/Work/Beta | Second\n~/Documents\n# end\n", dark: false)
        let folder = s.folder
        pull(s, "Documents", to: NSPoint(x: 80, y: 0))
        #expect(pins(s) == ["Work/Alpha", "Work/Beta", "Documents"], "the row of the place Documents is no pin")
        pull(s, "Second", to: NSPoint(x: 80, y: row(s, "Alpha").minY + 2))
        #expect(s.home.text(file) == "# mine\n~/Work/Beta | Second\n~/Work/Alpha\n~/Documents\n# end\n")
        pull(s, "Second", to: NSPoint(x: 80, y: s.window.sidebar.bounds.height - 20))
        #expect(pins(s) == ["Work/Alpha", "Documents", "Work/Beta"])
        // Out of the sidebar: nothing happens.
        pull(s, "Alpha", to: NSPoint(x: 600, y: 300))
        #expect(pins(s) == ["Work/Alpha", "Documents", "Work/Beta"] && s.folder == folder)
    }
    @Test func aClickStillOpensThePin() async {
        let s = await stage("~/Work/Alpha\n")
        let at = NSPoint(x: 80, y: row(s, "Alpha").midY)
        s.window.sidebar.mouseDown(with: mouse(.leftMouseDown, at, in: s))
        s.window.sidebar.mouseUp(with: mouse(.leftMouseUp, at, in: s))
        await s.settle()
        #expect(s.folder == "/Work/Alpha")
    }
}
