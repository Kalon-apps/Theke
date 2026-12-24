import AppKit
import BrowserCore
import FileWorker

/// Renaming many, folders around files, aliases and links, and the Trash.
extension BrowserController {
    func tidy(_ command: Command) {
        // First the answer, then something new; and a key that is held down does it once.
        guard question == nil, !isKeyHeld else { return }
        switch command {
        case .folder_with_selection:
            guard let paths = chosen() else { return }
            askName("New folder with \(what(paths))") { .gather(paths, in: $0, name: $1) }
        default: break
        }
    }
}
