import AppKit
import BrowserCore

/// Folders that open by themselves while something is dragged over them, and the way back: when the drag
/// ends without a drop in this window, one is where one was.
@MainActor final class Spring {
    /// `beside`: the folder is in the side that is not in use, which becomes the one in use.
    enum Target: Equatable { case folder(String, beside: Bool), tab(Int) }

    private unowned let window: BrowserController
    private(set) var armed: (target: Target, since: DispatchTime)?
    /// The tab that was in front before the first folder opened, and the way of each tab that was changed.
    private var back: (front: Pane, ways: [(pane: Pane, way: History)])?
    private var timer: Timer?
    private var keys: Any?
    private var released: DispatchTime?

    init(_ window: BrowserController) { self.window = window }

    /// What the drag is over now; nil if over nothing that could open. `paths` are what is dragged.
    func over(_ target: Target?, dragging paths: [String]) {
        let new = target.flatMap { mayOpen($0, paths) ? $0 : nil }
        guard new != armed?.target else { return }
        armed = new.map { ($0, .now()) }
        listen(armed != nil)
        if armed != nil { watch() } else if back == nil { stop() }
    }

    private func mayOpen(_ target: Target, _ paths: [String]) -> Bool {
        guard window.look.settings.fileChanges, !paths.isEmpty else { return false }
        switch target {
        case .tab(let i): return i != window.front && window.panes.indices.contains(i)
        case .folder(let folder, let beside):
            let shown = beside ? window.pane.beside?.folder : window.pane.folder
            // A look into some folders makes macOS ask the user, which the passing by of a drag must not do.
            return folder != shown && !paths.contains { Paths.isInside(folder, $0) } && window.app.mayLook(into: folder)
        }
    }

    /// The time is over, or Space was pressed.
    func openNow() {
        guard let target = armed?.target else { return }
        armed = nil
        listen(false)
        window.keepScroll()
        if back == nil { back = (window.pane, []) }
        switch target {
        case .tab(let i): keepWay(window.panes[i]); window.selectTab(i)
        case .folder(let folder, let beside):
            if beside { window.changeSides() }
            keepWay(window.pane)
            window.go(folder)
        }
    }
    private func keepWay(_ pane: Pane) {
        guard back?.ways.contains(where: { $0.pane === pane }) == false else { return }
        back?.ways.append((pane, pane.isUnread ? pane.history : pane.left()))
    }

    /// Something was dropped here, so one stays.
    func dropped() {
        back = nil
        stop()
    }

    func stop() {
        armed = nil
        back = nil
        released = nil
        timer?.invalidate()
        timer = nil
        listen(false)
    }

    private func goBack() {
        guard let back else { return }
        if let i = window.panes.firstIndex(where: { $0 === back.front || $0.beside === back.front }) {
            window.selectTab(i)
            if window.pane !== back.front { window.changeSides() }
        }
        let open = window.panes.flatMap { [$0, $0.beside] }
        for (pane, way) in back.ways where open.contains(where: { $0 === pane }) && pane.folder != way.current.folder { pane.travel(way) }
    }

    /// Runs only while a folder is about to open or has opened.
    private func watch() {
        guard timer == nil else { return }
        let timer = Timer(timeInterval: 0.05, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.tick() } }
        // While something is dragged the run loop is in another mode.
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }
    private func tick() {
        if window.app.outside.isDragging {
            released = nil
            if let armed, seconds(since: armed.since) >= window.app.outside.springDelay { openNow() }
        } else if let released {
            // The drop itself comes a moment after the button is let go.
            guard seconds(since: released) > 0.3 else { return }
            goBack()
            stop()
        } else { released = .now() }
    }

    private func listen(_ on: Bool) {
        if on, keys == nil {
            keys = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                let typed = event.charactersIgnoringModifiers
                return MainActor.assumeIsolated { self?.press(typed) == true } ? nil : event
            }
        }
        if !on, let keys { NSEvent.removeMonitor(keys); self.keys = nil }
    }
    /// Space opens at once.
    func press(_ typed: String?) -> Bool {
        guard armed != nil, typed == " " else { return false }
        openNow()
        return true
    }
}

/// The drags over the sidebar, the tabs and the path.
extension BrowserController {
    /// What would happen to a drop on a folder; and it may open, if the drag stays on it.
    func dragOver(_ folder: String?, _ info: NSDraggingInfo, as target: Spring.Target? = nil) -> NSDragOperation {
        let paths = app.outside.files(on: info.draggingPasteboard)
        spring.over(target ?? folder.map { .folder($0, beside: false) }, dragging: paths)
        return drop(paths, on: folder, info.draggingSourceOperationMask)
    }
    func dragLeft() { spring.over(nil, dragging: []) }
    func dropped(on folder: String, _ info: NSDraggingInfo) -> Bool {
        dropped(app.outside.files(on: info.draggingPasteboard), on: folder, info.draggingSourceOperationMask)
    }
}
