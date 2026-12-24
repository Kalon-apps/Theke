import AppKit
import BrowserCore

/// Each folder its own view, order and grouping, if the settings say so.
extension BrowserController {
    /// What was just chosen counts for this folder if folders keep their own, else for all from now on.
    func keepView(_ change: (inout Settings) -> Void) {
        guard app.settings.rememberPerFolder else { return app.prefer(change) }
        let sort = pane.shown.sort
        app.keep(.init(pane.folder, view: pane.view, sort: sort.key, reversed: sort.reversed, group: pane.grouping))
    }

    func forgetView() {
        guard app.settings.rememberPerFolder else { return say("Folders keep no view of their own. The settings switch that on, under Files") }
        guard app.forgetView(of: pane.folder) else { return say("“\(pane.title)” has no view of its own") }
        let usual = app.settings
        keepScroll()
        pane.view = usual.view
        pane.grouping = usual.group
        columns.setSort(usual.sort)
        pane.setSort(usual.sort)
        showPane()
        say("“\(pane.title)” is shown like other folders again")
    }
}
