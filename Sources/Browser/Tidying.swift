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
        case .go_trash: go(Trash.inHome(app.surroundings.home))
        case .put_back:
            guard let paths = chosen() else { return }
            guard paths.allSatisfy({ Paths.parent($0).map { Trash.holds($0, home: app.surroundings.home) } == true }) else { return say("Only items at the top level of the Trash can be put back") }
            putBack(paths)
        case .empty_trash: if mayChange() { emptyTrash() }
        default: break
        }
    }

    // MARK: The Trash

    func isInTrash(_ path: String) -> Bool { Trash.contains(path, home: app.surroundings.home) }

    /// Reads away from the window, and comes back with what it found. Meanwhile the key does nothing more.
    func lookUp<Found: Sendable>(_ look: @escaping @Sendable (Worker) -> Found, then: @escaping @MainActor (BrowserController, Found) -> Void) {
        guard !isLookingUp else { return }
        isLookingUp = true
        Work.begin()
        let worker = changes.worker
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let found = look(worker)
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    Work.end()
                    guard let self else { return }
                    self.isLookingUp = false
                    then(self, found)
                }
            }
        }
    }

    private func putBack(_ paths: [String]) {
        lookUp({ worker in
            let origins = worker.origins(paths)
            return (origins, Set(origins.values.compactMap(Paths.parent)).filter { AskDisk.what($0) != .folder })
        }) { window, found in window.putBack(paths, to: found.0, gone: found.1) }
    }
    private func putBack(_ paths: [String], to origins: [String: String], gone: Set<String>) {
        let unknown = paths.filter { origins[$0] == nil }, known = paths.filter { origins[$0] != nil }
        let those = unknown.isEmpty ? "" : "Only Finder knows the original location of \(what(unknown))"
        guard !known.isEmpty else {
            return tell("The original location is unknown", those + ". Choose “Put Back” in Finder, or cut it here and paste it where you want it.")
        }
        func go() { start(.putBack(known.map { PutBack($0, to: origins[$0]!, makesFolder: !gone.isEmpty) }), note: unknown.isEmpty ? nil : those) }
        guard !gone.isEmpty else { return go() }
        let lost = known.filter { Paths.parent(origins[$0]!).map(gone.contains) == true }
        ask(.init(title: gone.count == 1 ? "The folder “\(Paths.name(gone.first!))” no longer exists" : "\(Wording.grouped(gone.count)) folders no longer exist",
                  lines: [("", "\(what(lost.map { origins[$0]! })) \(lost.count == 1 ? "was in it" : "were in \(gone.count == 1 ? "it" : "them")").")], answers: [
            .init(title: "Recreate \(gone.count == 1 ? "Folder" : "Folders")", key: "return") { _ in go() },
            .init(title: "Move To…", key: "m") { [weak self] _ in
                guard let self else { return }
                app.outside.copyFiles(paths)
                changes.setCut(paths)
                say("Open the destination folder and paste")
            },
            .init(title: "Cancel", key: "escape") { _ in },
        ]))
    }

    private func emptyTrash() {
        let home = app.surroundings.home, disks = app.disks.map(\.path).filter { $0 != "/" }
        lookUp({ worker in
            let all = worker.trashContents([Trash.inHome(home)] + disks.map(Trash.onDisk))
            return (all, Worker.identities(of: all.paths))
        }) { window, found in window.askToEmpty(found.0, seen: found.1) }
    }
    private func askToEmpty(_ all: Trash.Contents, seen: [String: Worker.Identity]) {
        if all.paths.isEmpty {
            if all.closed.isEmpty { return say("The Trash is empty") }
            return tell("Full Disk Access is needed to show the Trash", "Turn it on for \(Product.name) in System Settings, under Privacy & Security, then reopen the app.")
        }
        let paths = all.paths, disks = Set(paths.compactMap(Paths.parent)).count
        ask(.init(title: "Empty Trash?", lines: [("", "\(Wording.count(paths.count, "item")), \(look.settings.wording.size(all.size))\(disks > 1 ? ", on \(disks) disks" : "")")] + lines(about: all.held, of: paths, isDeleting: true) + [("", "This can't be undone.")], answers: [
            .init(title: "Cancel", key: "escape") { _ in },
            .init(title: "Empty Trash", key: "y") { [weak self] _ in self?.start(.emptyTrash(paths), agreed: all.held, confirmed: seen) },
        ]))
    }

    private func renameMany() {
        guard chosen(isWhole: false) != nil else { return }
        let shown = pane.shown, rows = shown.selectedRows, paths = rows.map(pane.path)
        let folders = Set(paths.compactMap(Paths.parent))
        guard folders.count == 1, let folder = folders.first else { return say("The selected items are in different folders") }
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
        putOver(view)
        renameSheet = view
        view.frame = root.bounds
        view.takeKeys()
    }

    /// Goes to where a link or an alias leads.
    func showOriginal() {
        guard let path = pane.cursorPath else { return }
        Work.begin()
        DispatchQueue.global(qos: .userInitiated).async {
            let alias = AskDisk.alias(path), goal = AskDisk.goal(ofLink: path), isThere = goal.map { AskDisk.what($0) != .nothing } ?? false
            DispatchQueue.main.async { [weak self] in
                Work.end()
                guard let self else { return }
                let name = Paths.name(path)
                switch alias {
                case .folder(let target), .file(let target): go(Paths.parent(target) ?? "/", item: Paths.name(target))
                case .lost: say("The original of “\(name)” can't be found")
                case .none:
                    guard let goal else { return say("“\(name)” is not a link or an alias") }
                    guard isThere else { return say("The original of “\(name)” can't be found") }
                    go(Paths.parent(goal) ?? "/", item: Paths.name(goal))
                }
            }
        }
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
                    case .lost: say("The original of “\(Paths.name(path))” can't be found")
                    case .folder(let target): go(target)
                    case .file(let target): app.outside.open(URL(fileURLWithPath: target, isDirectory: false), with: nil) { _, _ in }
                    }
                }
            }
        }
    }
}
