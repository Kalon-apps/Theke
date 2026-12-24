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
        case .make_alias, .make_link:
            guard let paths = chosen() else { return }
            // Beside the originals, or here if they were found in several folders.
            let beside = Set(paths.compactMap(Paths.parent)), folder = beside.count == 1 ? beside.first! : pane.folder
            start(command == .make_alias ? .alias(paths, to: folder) : .link(paths, to: folder))
        case .rename_many: renameMany()
        default: break
        }
    }

    private func renameMany() {
        guard chosen() != nil else { return }
        let shown = pane.shown, rows = shown.selectedRows, paths = rows.map(pane.path)
        let folders = Set(paths.compactMap(Paths.parent))
        guard folders.count == 1, let folder = folders.first else { return say("These are in different folders") }
        let items = zip(rows, paths).map { row, path in
            let name = Paths.name(path), entry = shown.entry(row)
            return RenameRule.Item(name: name, ending: Names.split(name, isFolder: entry.opensAsFolder).ending, changed: entry.modified)
        }
        closeOverlays()
        top.stopEditing()
        let view = RenameView(look, RenameItems(folder: folder, paths: paths, items: items))
        view.onDone = { [weak self] all in
            self?.closeOverlays()
            if let all { self?.start(.renameMany(all)) }
        }
        root.addSubview(view)
        renameSheet = view
        view.frame = root.bounds
        view.takeKeys()
    }

    /// An alias leads on: into its folder, or to its file. `asItIs` opens what is none.
    func follow(_ path: String, asItIs: @escaping @MainActor () -> Void) {
        Work.begin()
        DispatchQueue.global(qos: .userInitiated).async {
            let alias = AskDisk.alias(path)
            DispatchQueue.main.async {
                MainActor.assumeIsolated { [weak self] in
                    Work.end()
                    guard let self else { return }
                    switch alias {
                    case .none: asItIs()
                    case .lost: say("There is nothing where “\(Paths.name(path))” leads")
                    case .folder(let target): go(target)
                    case .file(let target): app.outside.open(URL(fileURLWithPath: target, isDirectory: false), with: nil) { _, _ in }
                    }
                }
            }
        }
    }
}
