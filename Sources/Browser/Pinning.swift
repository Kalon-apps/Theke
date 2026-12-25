import AppKit
import BrowserCore

/// Folders that are dragged into the sidebar stay there, and pins are dragged into another order.
extension BrowserController {
    /// Whether what is dragged are folders only. The disk is asked away from the main thread, so the first answer is no.
    func canPin(_ info: NSDraggingInfo) -> Bool {
        let paths = app.outside.files(on: info.draggingPasteboard)
        if let known = draggedFolders, known.paths == paths { return known.areAll }
        draggedFolders = (paths, false)
        Work.begin()
        DispatchQueue.global(qos: .userInitiated).async {
            let areAll = !paths.isEmpty && paths.allSatisfy(AskDisk.isFolderToPin)
            DispatchQueue.main.async { [weak self] in
                MainActor.assumeIsolated {
                    Work.end()
                    if self?.draggedFolders?.paths == paths { self?.draggedFolders?.areAll = areAll }
                }
            }
        }
        return false
    }

    func pin(_ info: NSDraggingInfo, before: String?) -> Bool {
        guard canPin(info) else { return false }
        let folders = app.outside.files(on: info.draggingPasteboard), home = app.surroundings.home
        spring.dropped()
        let isWritten = app.changePins { pins in for folder in folders { pins.put(folder, before: before, home: home) } }
        say(!isWritten ? "The pinned folders can't be saved" : folders.count == 1 ? "“\(Paths.name(folders[0]))” pinned to the sidebar" : "\(folders.count) folders pinned to the sidebar")
        return isWritten
    }

    func movePin(_ folder: String, before: String?) {
        let home = app.surroundings.home
        if !app.changePins({ $0.put(folder, before: before, home: home) }) { say("The pinned folders can't be saved") }
    }
}
