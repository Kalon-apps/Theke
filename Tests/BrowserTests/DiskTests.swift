import AppKit
@testable import BrowserCore
import TestFolders
import Testing
@testable import Browser

@Suite(.serialized) @MainActor struct DisksInTheSidebarTests {
    private func disk(_ name: String, image: Bool = false) -> Disk { Disk(name: name, path: "/Volumes/" + name, free: 1, total: 2, canEject: true, isImage: image) }
    private func titles(_ s: Stage) -> [String] { s.window.sidebar.rows.filter { $0.section == .disks }.map(\.place.title) }

    @Test func severalImagesAreOneRow() async {
        let s = await Stage(.ordinary())
        s.app.show([disk("Installer", image: true), disk("Stick"), disk("Other", image: true)])
        #expect(titles(s) == ["Stick", "2 disk images"])
        let sidebar = s.window.sidebar
        sidebar.zones.first { $0.name == "Show 2 disk images" }!.action()
        #expect(titles(s) == ["Stick", "2 disk images", "Installer", "Other"])
        #expect(sidebar.zones.contains { $0.name == "Eject Installer" })
        sidebar.zones.first { $0.name == "Hide 2 disk images" }!.action()
        #expect(titles(s) == ["Stick", "2 disk images"])
        #expect(!sidebar.zones.contains { $0.name == "Eject 2 disk images" })
    }
    @Test func oneImageNeedsNoFold() async {
        let s = await Stage(.ordinary())
        s.app.show([disk("Installer", image: true), disk("Stick")])
        #expect(titles(s) == ["Stick", "Installer"])
    }
    @Test func theSetting() async {
        let all = await Stage(.ordinary(), config: "[sidebar]\ndisk_images = \"all\"")
        all.app.show([disk("a", image: true), disk("Stick"), disk("b", image: true)])
        #expect(titles(all) == ["Stick", "a", "b"])
        let none = await Stage(.ordinary(), config: "[sidebar]\ndisk_images = \"none\"")
        none.app.show([disk("a", image: true), disk("Stick")])
        #expect(titles(none) == ["Stick"])
    }
    @Test func theKeysOpenTheFold() async {
        let s = await Stage(.ordinary(), config: "[sidebar]\nplaces = [\"home\"]")
        s.app.show([disk("a", image: true), disk("b", image: true)])
        await s.press("tab j return")
        #expect(titles(s) == ["2 disk images", "a", "b"] && s.window.sidebar.cursor == 1 && s.folder == "")
        await s.press("T cmd+return shift+return m")
        #expect(s.window.panes.count == 1 && s.app.windows.count == 1, "the row is not a folder")
    }
}

/// Disks come and go while somebody is working, and nothing of that work is lost.
@Suite(.serialized) @MainActor struct DisksThatComeAndGoTests {
    private func disk(_ name: String) -> Disk { Disk(name: name, path: "/Volumes/" + name, free: 1, total: 2, canEject: true, isImage: false) }
    private func comeAndGo(_ s: Stage) async {
        for all in [[disk("A"), disk("Stick")], [disk("Stick")], [], [disk("New")]] { s.app.show(all); s.app.changes.recover(); await s.settle() }
    }
    private func mouse(_ s: Stage, _ type: NSEvent.EventType, _ at: CGPoint) -> NSEvent {
        NSEvent.mouseEvent(with: type, location: s.window.sidebar.convert(at, to: nil), modifierFlags: [], timestamp: 0, windowNumber: s.window.window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
    }

    @Test func whatIsSelectedAndTypedStays() async {
        let s = await Stage(.ordinary(), at: "Documents")
        await s.press("cmd+a")
        let selected = s.selected, folder = s.folder
        await comeAndGo(s)
        #expect(!selected.isEmpty && s.selected == selected && s.folder == folder)
        await s.press("cmd+f x")
        let typed = s.window.top.typed, editing = s.window.top.editing
        await comeAndGo(s)
        #expect(typed == "x" && s.window.top.typed == typed && s.window.top.editing == editing && editing != nil)
    }
    @Test func aNameThatIsBeingTypedStays() async {
        let s = await Stage.changing(at: "Documents")
        await s.press("f2")
        await s.press("half")
        let field = s.window.renaming?.field, text = field?.text.stringValue
        await comeAndGo(s)
        #expect(field != nil && s.window.renaming?.field === field && field?.text.stringValue == text && text?.hasPrefix("half") == true && field?.text.currentEditor() != nil, "\(text ?? "none")")
    }
    @Test func aQuestionStays() async {
        let s = await Stage(.ordinary())
        s.window.ask(.init(title: "Really?", lines: [], answers: [.init(title: "Cancel", key: "escape") { _ in }]))
        let question = s.window.question
        await comeAndGo(s)
        #expect(question != nil && s.window.question === question)
    }
    @Test func anOpenMenuStays() async {
        let s = await Stage(.ordinary())
        s.app.popUp(.make("", [MenuLine("Open") {}, MenuLine("Rename") {}]), around: CGRect(x: 100, y: 100, width: 0, height: 0), in: s.window.root, isPressed: false)
        let menu = s.app.popUpMenu
        menu?.levels.first?.lit = 1
        await comeAndGo(s)
        #expect(menu?.isOpen == true && s.app.popUpMenu === menu && menu?.levels.first?.lit == 1)
        menu?.close()
    }
    @Test(arguments: ["Stick", "Eject Stick"]) func aClickGoesToWhatWasPressed(name: String) async {
        let s = await Stage(.ordinary()), sidebar = s.window.sidebar
        var done: [String] = []
        sidebar.onOpen = { done.append($0.path) }
        sidebar.onEject = { done.append("Eject " + $0.path) }
        s.app.show([disk("Stick")])
        func middle() -> CGPoint { let r = sidebar.zones.first { $0.name == name }!.rect; return CGPoint(x: r.midX, y: r.midY) }
        let at = middle()
        sidebar.mouseDown(with: mouse(s, .leftMouseDown, at))
        s.app.show([disk("A"), disk("Stick")])
        sidebar.mouseUp(with: mouse(s, .leftMouseUp, at))
        #expect(done == [name == "Stick" ? "/Volumes/Stick" : "Eject /Volumes/Stick"])
        // Gone meanwhile: nothing, and surely not the one that is there now.
        done = []
        let again = middle()
        s.app.show([disk("Stick"), disk("Z")]); s.app.show([disk("A"), disk("Stick")])
        sidebar.mouseDown(with: mouse(s, .leftMouseDown, again))
        s.app.show([disk("A"), disk("Z")])
        sidebar.mouseUp(with: mouse(s, .leftMouseUp, again))
        #expect(done.isEmpty)
        // Let go elsewhere, a press is taken back, as always.
        sidebar.mouseDown(with: mouse(s, .leftMouseDown, again))
        sidebar.mouseUp(with: mouse(s, .leftMouseUp, CGPoint(x: again.x, y: 60)))
        #expect(done.isEmpty)
    }
    @Test func theCursorStaysOnItsRow() async {
        let s = await Stage(.ordinary()), sidebar = s.window.sidebar
        s.app.show([disk("Stick")])
        await s.press("tab")
        sidebar.cursor = sidebar.rows.firstIndex { $0.place.title == "Stick" }
        s.app.show([disk("A"), disk("Stick")])
        #expect(sidebar.cursor.map { sidebar.rows[$0].place.title } == "Stick")
        s.app.show([disk("A")])
        #expect(sidebar.cursor.map(sidebar.rows.indices.contains) == true, "a row that is there")
    }
    @Test func whatIsDroppedGoesWhereTheMarkWas() async {
        let s = await Stage(.ordinary()), sidebar = s.window.sidebar
        var done: [String] = []
        sidebar.onDragOver = { place, _ in place == nil ? [] : .copy }
        sidebar.onDrop = { place, _ in done.append(place.path); return true }
        sidebar.canPin = { _ in false }
        s.app.show([disk("Stick")])
        let r = sidebar.zones.first { $0.name == "Stick" }!.rect
        let drag = FakeDrag([s.home.path + "/Work"]).at(NSPoint(x: r.midX, y: r.midY), in: sidebar)
        #expect(sidebar.draggingUpdated(drag) == .copy)
        s.app.show([disk("A"), disk("Stick")])
        #expect(sidebar.performDragOperation(drag) && done == ["/Volumes/Stick"])
        #expect(sidebar.draggingUpdated(drag) == .copy)
        s.app.show([])
        #expect(!sidebar.performDragOperation(drag) && done.count == 1, "its disk is gone")
    }
}

@Suite(.serialized) @MainActor struct ColumnWidthTests {
    @Test(arguments: [460, 740, 1000, 1120, 1700]) func columnsFillTheWindow(width: Double) async {
        let s = await Stage(.ordinary(), config: "[list]\nview = \"columns\"", at: "Documents/Notes", size: NSSize(width: width, height: 500))
        let columns = s.window.columns, visible = columns.bounds.width, each = columns.shownWidth
        let count = visible / each
        #expect(abs(count - count.rounded()) < 0.001 && each >= 120, "\(count) columns")
        #expect(each > 220 / 1.5 && (each < 220 * 1.5 || count == 1))
    }
}

/// A disk that doesn't answer, as a network disk whose server is gone.
@Suite(.serialized) @MainActor struct SlowDiskTests {
    /// The longest time the main thread was busy during `work`.
    private func longestPause(_ work: () async -> Void) async -> Double {
        final class Pause: @unchecked Sendable { var last = DispatchTime.now(), longest = 0.0 }
        let pause = Pause(), timer = DispatchSource.makeTimerSource(queue: .main)
        timer.schedule(deadline: .now(), repeating: .milliseconds(5))
        timer.setEventHandler { pause.longest = max(pause.longest, seconds(since: pause.last)); pause.last = .now() }
        timer.resume()
        await work()
        try? await Task.sleep(for: .milliseconds(50))
        timer.cancel()
        return pause.longest
    }

    /// Other tests share the main thread and may hold it while they make their files. A fault of the program shows every time.
    @Test(arguments: ["list", "columns"]) func aDiskThatDoesNotAnswerNeverHoldsUpTheWindow(view: String) async {
        var tries: [(pause: Double, untilItSaysSo: Double)] = []
        func isGood() -> Bool { tries.last!.pause < 4 && tries.last!.untilItSaysSo < 0.5 }
        repeat { tries.append(await withASlowDisk(view)) } while !isGood() && tries.count < 3
        #expect(isGood(), "the window stood still, and said only then that it reads: \(tries) s")
    }
    private func withASlowDisk(_ view: String) async -> (Double, Double) {
        let home = TestFolder.ordinary()
        home.file("Slow/in/file.txt"); home.file("Slow/a.txt"); home.folder("Slow/Tool.app")
        let s = await Stage(home, config: "[list]\nview = \"\(view)\"\n[look]\nicons = \"system\"")
        nonisolated(unsafe) var isAskedHere: [String] = [], isSilent = true
        Fence.slowDisk = { if $0.hasPrefix(home.path + "/Slow") { if Thread.isMainThread { isAskedHere.append($0) }; for _ in 0..<6000 where isSilent { usleep(10_000) }; usleep(1_200_000) } }
        defer { Fence.slowDisk = nil }
        var wasReading = false, stayedAtFirst = false, untilItSaysSo = 0.0, seen = ""
        let pause = await longestPause {
            s.window.go(home.path + "/Slow")
            stayedAtFirst = s.folder == ""
            // The disk says nothing before that. Tests that make disks can hold the main thread for many seconds.
            let start = DispatchTime.now()
            @MainActor func isSaid() -> Bool { s.folder == "/Slow" && s.pane.state == .reading && s.status == "Loading…" }
            while !isSaid(), seconds(since: start) < 30 { try? await Task.sleep(for: .milliseconds(10)) }
            wasReading = isSaid()
            untilItSaysSo = seconds(since: start)
            seen = "\(s.folder), \(s.pane.state), \(s.status), after \(untilItSaysSo) s"
            isSilent = false
            await s.press("t cmd+w")
            await s.settle()
            for key in ["j", "j", "k", "R", "return", "z c", "z l", "cmd+c", "O", "ctrl+return", "h"] { await s.press(key) }
            s.app.open(home.path + "/Slow/a.txt")
            s.window.open(typed: "~/Slow/in")
            await s.settle()
        }
        #expect(stayedAtFirst && wasReading, "the old folder stays for a moment, then the window says that it reads: \(seen)")
        #expect(isAskedHere.isEmpty)
        return (pause, untilItSaysSo)
    }

    @Test func nothingInTheWindowAsksADiskByItself() throws {
        // These wait for the disk. They belong into BrowserCore, where they are called away from the main thread.
        let sources = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Sources/Browser")
        // The program's own files in Home, which are small, and what is only called in the background.
        let allowed = ["App.swift": ["contents(atPath", "fileExists("], "Check.swift": ["contents(atPath"], "Terminal.swift": ["fileExists("], "PreviewLoader.swift": ["stat("], "Inside.swift": ["stat("], "MeasureCopy.swift": ["fileExists(", "contentsOfDirectory"]]
        for file in try FileManager.default.contentsOfDirectory(at: sources, includingPropertiesForKeys: nil) {
            let text = try String(contentsOf: file, encoding: .utf8)
            for word in ["stat(", "realpath(", "contents(atPath", "fileExists(", "contentsOfDirectory", "forFile: pane", "resourceValues", "attributesOfItem"] where text.replacingOccurrences(of: "fstat(", with: "").contains(word) {
                #expect(allowed[file.lastPathComponent]?.contains(word) == true, "\(file.lastPathComponent) has \(word)")
            }
        }
    }
}
