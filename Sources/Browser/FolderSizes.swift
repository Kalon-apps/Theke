import BrowserCore
import Foundation

/// Adds up what is in folders, away from the main thread.
enum FolderSizes {
    /// `tell` gets a few times a second what is known of the folders that are done and of the one under way, and at the end, unless it was stopped.
    @MainActor static func measure(_ paths: [String], mayLook: @escaping @Sendable (String) -> Bool, _ stop: StopSign,
                                   tell: @escaping @MainActor (_ done: [String: TreeSize], _ soFar: TreeSize, _ isLast: Bool) -> Void) {
        Work.begin()
        DispatchQueue.global(qos: .userInitiated).async {
            var done: [String: TreeSize] = [:], told = DispatchTime.now()
            for path in paths where !stop.isUp {
                done[path] = TreeSize.of(path, mayLook: mayLook, goOn: { !stop.isUp }) { soFar in
                    guard seconds(since: told) > 0.15 else { return }
                    told = .now()
                    let done = done
                    DispatchQueue.main.async { if !stop.isUp { tell(done, soFar, false) } }
                }
            }
            let all = done
            DispatchQueue.main.async {
                Work.end()
                if !stop.isUp { tell(all, TreeSize(), true) }
            }
        }
    }
}

extension BrowserController {
    /// Measures the folders that are selected, or all of them if not several items are. Their sizes come into the list one after the other.
    func measureFolders() {
        let pane = pane, shown = pane.shown, chosen = shown.selectedCount > 1 ? shown.selectedRows : Array(shown.rows.indices)
        let rows = chosen.filter { shown.entry($0).flags.contains(.folder) }
        guard !rows.isEmpty else { return say("There are no folders here to measure") }
        let names = Dictionary(uniqueKeysWithValues: rows.map { (pane.path($0), shown.relativePath($0)) }), stop = StopSign()
        pane.stopMeasuring()
        pane.measuring = (stop, 0)
        showStatus()
        FolderSizes.measure(rows.map(pane.path), mayLook: app.placesToLook, stop) { [weak self, weak pane] done, soFar, isLast in
            guard let self, let pane else { return }
            // Nothing is said of a folder that could not even be opened.
            let known = done.filter { $0.value.items > 0 || $0.value.leftOut == 0 }, all = done.values.reduce(soFar, +)
            shown.addSizes(Dictionary(uniqueKeysWithValues: known.map { (names[$0.key]!, $0.value.bytes) }), sorts: isLast)
            pane.measuring = isLast ? nil : (stop, all.bytes)
            self.pane(pane, changed: .rows)
            guard isLast else { return }
            self.pane(pane, says: "Measured \(Wording.count(known.count, "folder")), \(look.settings.wording.size(all.bytes))"
                + (all.leftOut > 0 ? ". \(Wording.count(all.leftOut, "folder")) could not be looked into" : ""))
        }
    }
}
