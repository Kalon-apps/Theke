import AppKit
import BrowserCore

/// A tab that leaves its window, with its history and all, for one of its own or for another one.
extension BrowserController {
    func giveOwnWindow(_ i: Int, at point: NSPoint? = nil) {
        guard panes.indices.contains(i) else { return }
        guard panes.count > 1 else { return say("This window has only one tab") }
        let size = window.frame.size, given = take(i), new = app.openWindow([given.folder], size: size)
        new.panes[0].close()
        new.panes = []
        new.receive(given)
        // The tab comes to lie where the pointer let go of it.
        if let point, app.outside.showsWindows { new.window.setFrameTopLeftPoint(NSPoint(x: point.x - 220, y: point.y + 80)) }
    }

    /// A tab was let go beside the row of tabs. `point` is on the screen.
    func letGo(_ i: Int, at point: NSPoint) {
        unsay()
        guard panes.indices.contains(i) else { return }
        let below = app.windows.filter { $0.window.frame.contains(point) }.min { $0.window.orderedIndex < $1.window.orderedIndex }
        guard let below, below !== self else { if panes.count > 1 { giveOwnWindow(i, at: point) }; return }
        guard below.panes.count < 32 else { return say("That window has reached the limit of 32 tabs") }
        // A name that is being typed counts first; it becomes a change of its own.
        renaming?.field.finish()
        // With its last tab the window would close, and what it still does would stop.
        guard panes.count > 1 || changes.job(of: self) == nil && awaited == 0 else { return say("This window is still busy. Move its last tab when it has finished") }
        let given = take(i)
        below.receive(given)
        if app.outside.showsWindows { below.window.makeKeyAndOrderFront(nil) }
    }

    /// Takes a tab out of this window, which closes when it was the last one.
    private func take(_ i: Int) -> Pane {
        renaming?.field.finish()
        top.stopEditing()
        keepScroll()
        let given = panes.remove(at: i)
        guard !panes.isEmpty else {
            // The window needs one while it closes.
            panes = [Pane(given.folder, app.settings, home: app.surroundings.home)]
            window.close()
            return given
        }
        if i < front || front == panes.count { front -= 1 }
        if pane.isUnread { pane.go(pane.folder) }
        showPane()
        return given
    }

    private func receive(_ given: Pane) {
        top.stopEditing()
        if !panes.isEmpty { keepScroll() }
        for side in given.sides {
            side.owner = self
            side.folderView = { [weak app] in app?.folderView($0) }
        }
        front = panes.isEmpty ? 0 : front + 1
        panes.insert(given, at: front)
        isInSidebar = false
        if given.isUnread { given.go(given.folder) } else { given.refresh() }
        showPane()
    }
}
