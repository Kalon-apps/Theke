import AppKit
import BrowserCore
import QuickLookUI

/// macOS's own quick preview, as with Space in Finder. The keys that move still move, so one can look through a folder.
@MainActor final class QuickLook: NSObject, @preconcurrency QLPreviewPanelDataSource, @preconcurrency QLPreviewPanelDelegate {
    private(set) var paths: [String] = []
    /// Gets the keys that the panel doesn't use.
    var onKey: (NSEvent) -> Bool = { _ in false }
    private(set) var isOpen = false

    /// Never asks for the panel before it is needed; that alone would load it.
    func toggle(_ paths: [String]) {
        if isOpen { close(); return }
        self.paths = paths
        QLPreviewPanel.shared().makeKeyAndOrderFront(nil)
    }
    func close() { if isOpen { QLPreviewPanel.shared().orderOut(nil) } }
    func show(_ paths: [String]) {
        guard isOpen, paths != self.paths else { return }
        self.paths = paths
        QLPreviewPanel.shared().reloadData()
    }

    func begin(_ panel: QLPreviewPanel) { isOpen = true; panel.dataSource = self; panel.delegate = self }
    func end(_ panel: QLPreviewPanel) { isOpen = false; panel.dataSource = nil; panel.delegate = nil }

    func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int { paths.count }
    func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> QLPreviewItem! {
        paths.indices.contains(index) ? NSURL(fileURLWithPath: paths[index], isDirectory: false) : nil
    }
    func previewPanel(_ panel: QLPreviewPanel!, handle event: NSEvent!) -> Bool { event.type == .keyDown && onKey(event) }
}
