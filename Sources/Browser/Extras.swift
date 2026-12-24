import AppKit
import BrowserCore
import FileWorker
import UniformTypeIdentifiers

/// What macOS offers for files: programs, sharing, servers, disks.
extension BrowserController {
    func extra(_ command: Command) {
        switch command {
        case .share:
            guard let view = active, !pane.chosenPaths.isEmpty else { return say("Nothing is selected") }
            guard !holdsHidden() else { return }
            app.outside.share(pane.chosenPaths, at: pane.shown.cursor.map(view.rect) ?? view.visibleRect, in: view)
        case .show_info: showInfo()
        case .edit_tags: chosen().map { editTags(of: $0) }
        case .folder_sizes: measureFolders()
        case .go_applications: go(app.outside.programFolders[0])
        case .connect_server: show(servers())
        case .eject:
            let chosen = isInSidebar ? sidebar.cursor.flatMap { sidebar.rows[$0].disk } : nil
            guard let disk = chosen ?? Disk.holding(pane.folder, in: app.disks) else { return }
            guard disk.canEject else { return say("“\(disk.name)” belongs to this Mac and can't be taken out") }
            eject(disk.path, disk.name)
        default: break
        }
    }

    /// For what was chosen a moment ago: does nothing if the folder has changed since.
    func ifStillChosen(_ paths: [String], _ work: () -> Void) { if pane.chosenPaths == paths { work() } else { say("This folder has just changed, so nothing was done") } }

    // MARK: Info

    /// Of the selected items, or of the folder itself if none is.
    func showInfo() {
        if isInSidebar, let row = sidebar.cursor.map({ sidebar.rows[$0] }), row.isFolder { return showInfo(ofFolder: row.place.path, row.place.title) }
        let shown = pane.shown, rows = shown.chosenRows, paths = pane.chosenPaths
        guard let first = rows.first else { return showInfo(ofFolder: pane.folder, pane.title) }
        let places = Set(paths.compactMap(Paths.parent)), isOne = rows.count == 1, kind = shown.kind(first)
        show(.init(paths: paths, folders: zip(rows, paths).filter { shown.entry($0.0).flags.contains(.folder) }.map(\.1), title: isOne ? shown.name(first) : Wording.count(rows.count, "item"),
                   kind: isOne ? kind.name : "", symbol: isOne ? kind.symbol : "square.on.square", isPicture: isOne && kind.family == .picture,
                   place: places.count == 1 ? Paths.short(places.first!, home: app.surroundings.home) : "\(Wording.count(places.count, "folder"))"))
    }
    func showInfo(ofFolder path: String, _ title: String) {
        show(.init(paths: [path], folders: [path], title: title, kind: "Folder", symbol: "folder.fill", isPicture: false, place: Paths.short(Paths.parent(path) ?? path, home: app.surroundings.home)))
    }
    private func show(_ subject: InfoView.Subject) {
        let view = InfoView(look, subject, mayLook: app.placesToLook)
        view.change = { [weak self] in if let self, mayChange() { start(.attributes(subject.paths, $0)) } }
        view.editTags = { [weak self] in self?.editTags(of: subject.paths) { self?.show(subject) } }
        view.copy = { [weak self] in self?.app.outside.copy($0); self?.say("Copied the checksum") }
        view.clipboard = { [weak self] in self?.app.outside.clipboardText }
        show(view)
    }

    // MARK: Programs

    /// The ending that all selected files have, if it is one that macOS knows.
    var chosenKind: (ending: String, type: UTType)? {
        let shown = pane.shown, endings = Set(shown.chosenRows.prefix(2000).map { shown.listing.fileExtension(Int(shown.rows[$0])) })
        guard endings.count == 1, let ending = endings.first, let type = UTType(filenameExtension: ending), !type.isDynamic else { return nil }
        return (ending, type)
    }
    /// Those that can open all selected files, the usual one first. Asked by the ending, so that a disk that doesn't answer can't hold up the menu.
    func fittingPrograms() -> (all: [URL], usual: URL?) {
        let shown = pane.shown, types = Array(Set(shown.chosenRows.prefix(2000).map { UTType(filenameExtension: shown.listing.fileExtension(Int(shown.rows[$0]))) ?? .plainText }))
        guard let first = types.first else { return ([], nil) }
        let usual = types.count == 1 ? NSWorkspace.shared.urlForApplication(toOpen: first) : nil
        var all = NSWorkspace.shared.urlsForApplications(toOpen: first)
        for type in types.dropFirst() { let others = Set(NSWorkspace.shared.urlsForApplications(toOpen: type)); all.removeAll { !others.contains($0) } }
        all.sort { ($0 == usual ? "" : $0.lastPathComponent.lowercased()) < ($1 == usual ? "" : $1.lastPathComponent.lowercased()) }
        return (all, all.first == usual ? usual : nil)
    }
    func openAlways(_ kind: (ending: String, type: UTType), with program: URL) {
        let name = Paths.name(program.deletingPathExtension().path)
        app.outside.setUsual(program, for: kind.type) { [weak self] isDone in
            self?.say(isDone ? "“.\(kind.ending)” files open with \(name) from now on" : "macOS did not let \(name) become the usual program for “.\(kind.ending)” files")
        }
    }
    /// All programs of this Mac in a list.
    func chooseProgram(always: Bool) {
        let folders = app.outside.programFolders, paths = pane.chosenPaths, kind = chosenKind, acts = acts, fitting = Set(fittingPrograms().all.map(\.path))
        Work.begin()
        DispatchQueue.global(qos: .userInitiated).async {
            let all = folders.flatMap { folder in
                (try? FolderReader.read(folder)).map { list in (0..<list.count).filter { list.fileExtension($0) == "app" && !list.entries[$0].flags.contains(.hidden) }.map { Paths.join(folder, list.name($0)) } } ?? []
            }.sorted { Paths.name($0).lowercased() < Paths.name($1).lowercased() }
            DispatchQueue.main.async { [weak self] in
                Work.end()
                // By now something else may have been begun.
                guard let self, acts == self.acts else { return }
                show(ChoiceView(look, hint: always ? "Always open “.\(kind?.ending ?? "")” with…" : "Open with…", nothing: "No program is called that", all.map { path in
                    let name = String(Paths.name(path).dropLast(4))
                    return Choice(id: path, title: name, detail: fitting.contains(path) ? "made for this" : "", rank: fitting.contains(path) ? 0 : 1, sign: .program(path)) { [weak self] in
                        self?.closeOverlays()
                        self?.ifStillChosen(paths) { if always, let kind { self?.openAlways(kind, with: URL(fileURLWithPath: path)) } else { self?.openChosen(with: URL(fileURLWithPath: path)) } }
                    }
                }))
            }
        }
    }

    // MARK: Servers and disks

    /// The addresses used last, and the one that is typed.
    private func servers() -> ChoiceView {
        func line(_ address: String, _ title: String) -> Choice {
            Choice(id: address, title: title, sign: .symbol("network")) { [weak self] in self?.closeOverlays(); self?.connect(to: address) }
        }
        var all = app.servers.map { line($0, $0) }
        if !all.isEmpty { all.append(Choice(id: "", title: "Forget these addresses", rank: 1, sign: .symbol("xmark.circle")) { [weak self] in self?.closeOverlays(); self?.app.servers = [] }) }
        let list = ChoiceView(look, hint: "Address of a server, such as nas.local or smb://nas.local/films", nothing: "Type the address of a server", all)
        let known = Set(app.servers)
        list.offers = { text in Server.address(text).map { known.contains(Server.withoutPassword($0)) ? [] : [line($0.absoluteString, "Connect to \(Server.withoutPassword($0))")] } ?? [] }
        return list
    }
    private func connect(to address: String) {
        guard let url = Server.address(address) else { return }
        let shown = Server.withoutPassword(url)
        app.servers = Array(([shown] + app.servers.filter { $0 != shown }).prefix(10))
        // A web address would open in the browser; the Finder takes it for a disk.
        let finder = url.scheme?.hasPrefix("http") == true ? URL(fileURLWithPath: "/System/Library/CoreServices/Finder.app") : nil
        app.outside.open(url, with: finder) { _, error in
            guard error != nil else { return }
            DispatchQueue.main.async { [weak self] in MainActor.assumeIsolated { self?.say("macOS can't connect to \(shown)") } }
        }
        say("macOS connects to \(shown). Then it stands with the disks at the left")
    }

    func eject(_ path: String, _ name: String) {
        say("Ejecting “\(name)”…")
        app.outside.eject(path) { [weak self] isOut in
            guard let self else { return }
            guard isOut else { return say("“\(name)” is still in use and was not ejected") }
            for pane in app.windows.flatMap(\.panes).flatMap(\.sides) where Paths.isInside(pane.folder, path) { pane.go(app.surroundings.home) }
            say("“\(name)” can be taken out")
        }
    }
}

/// Services of other programs for the selected files.
extension BrowserWindow: @preconcurrency NSServicesMenuRequestor {
    static let sent: [NSPasteboard.PasteboardType] = [.fileURL, .init("NSFilenamesPboardType")]
    override func validRequestor(forSendType send: NSPasteboard.PasteboardType?, returnType: NSPasteboard.PasteboardType?) -> Any? {
        if let send, BrowserWindow.sent.contains(send), returnType == nil, controller?.pane.chosenPaths.isEmpty == false { return self }
        return super.validRequestor(forSendType: send, returnType: returnType)
    }
    func writeSelection(to board: NSPasteboard, types: [NSPasteboard.PasteboardType]) -> Bool {
        guard let controller, case let paths = controller.pane.chosenPaths, !paths.isEmpty, !controller.holdsHidden() else { return false }
        board.clearContents()
        return board.writeObjects(paths.map { NSURL(fileURLWithPath: $0, isDirectory: false) })
    }
}
