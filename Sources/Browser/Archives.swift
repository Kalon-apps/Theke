import AppKit
import BrowserCore
import FileWorker

/// Making archives and taking files out of them: the questions before and the words after.
extension BrowserController {
    func archive(_ command: Command) {
        guard question == nil, !isKeyHeld else { return }
        if let archive = pane.archive { return takeOut(from: archive, all: pane.shown.selectedCount == 0, elsewhere: command == .extract_to) }
        guard let paths = chosen() else { return }
        switch command {
        case .compress: start(.compress(paths, to: Paths.join(place(of: paths), Names.join(archiveName(paths), ".zip")), .zip))
        case .compress_as: askHow(paths)
        case .extract: extract(paths, to: place(of: paths))
        case .extract_to: show(folders("Extract \(what(paths)) to…") { [weak self] in self?.extract(paths, to: $0) })
        default: break
        }
    }
    /// The button above the files.
    func takeOut(all: Bool) { if question == nil, let archive = pane.archive { takeOut(from: archive, all: all) } }
    /// The selected items, or everything, go beside the archive or to a folder that is asked for.
    private func takeOut(from archive: String, all: Bool, elsewhere: Bool = false) {
        guard mayChange(), let folder = Paths.parent(archive) else { return }
        let only = all ? nil : pane.chosenPaths.map { String($0.dropFirst(archive.count + 1)) }
        guard elsewhere else { return extract([archive], to: folder, only: only) }
        show(folders("Extract \(only.map(what) ?? "“\(Paths.name(archive))”") to…") { [weak self] in self?.extract([archive], to: $0, only: only) })
    }

    /// The folder they are all in. What was found in several folders belongs to the one that is shown.
    private func place(of paths: [String]) -> String {
        guard let folder = Paths.parent(paths[0]), paths.allSatisfy({ Paths.parent($0) == folder }) else { return pane.folder }
        return folder
    }
    private func archiveName(_ paths: [String]) -> String { paths.count == 1 ? Paths.name(paths[0]) : "Archive" }

    /// The name and the kind of the archive.
    private func askHow(_ paths: [String]) {
        let folder = place(of: paths), proposed = archiveName(paths)
        func goal(_ view: QuestionView) -> (name: String, kind: ArchiveKind) {
            let typed = view.typed.trimmingCharacters(in: .whitespaces), kind = ArchiveKind.allCases[view.way], ending = "." + kind.rawValue
            // The ending may be typed as well. The one of an archive that goes into another one doesn't count.
            return (typed.isEmpty || typed != proposed && typed.lowercased().hasSuffix(ending) ? typed : typed == proposed ? Names.join(typed, ending) : typed + ending, kind)
        }
        ask(.init(title: "Compress \(what(paths))", answers: [
            .init(title: "Compress", key: "return", check: { [weak self] view in
                let name = goal(view).name
                if let trouble = Names.check(name, was: Paths.name(paths[0])) { view.complaint = name.isEmpty ? "It needs a name" : trouble.reason.prefix(1).uppercased() + trouble.reason.dropFirst() }
                else if folder == self?.pane.folder, self?.pane.model.row(named: name) != nil { view.complaint = "There is already “\(name)” here" }
                return view.complaint == nil
            }) { [weak self] view in if let view { self?.start(.compress(paths, to: Paths.join(folder, goal(view).name), goal(view).kind)) } },
            .init(title: "Cancel", key: "escape") { _ in },
        ], field: (proposed, "Name"), ways: ArchiveKind.allCases.map { .init(title: $0.rawValue, note: $0.note) }))
    }

    /// Folders to choose from: those that are open, those at the side, and any path that is typed.
    private func folders(_ title: String, _ run: @escaping (String) -> Void) -> ChoiceView {
        let home = app.surroundings.home, here = pane.archive.flatMap(Paths.parent) ?? pane.folder
        func choice(_ path: String, _ title: String, _ symbol: String = "folder", words: [String] = []) -> Choice {
            Choice(id: path, title: title, detail: title.contains("/") ? "" : Paths.short(path, home: home), words: words, sign: .symbol(symbol)) { [weak self] in self?.closeOverlays(); run(path) }
        }
        var seen: Set = [here, home + "/.Trash"]
        let open = app.windows.flatMap(\.panes).filter { $0.archive == nil }.map(\.folder).filter { seen.insert($0).inserted }.map { choice($0, Paths.name($0)) }
        let known = open + sidebar.rows.filter { $0.isFolder && seen.insert($0.place.path).inserted }.map { choice($0.place.path, $0.place.title, $0.place.symbol) }
        let list = ChoiceView(look, hint: title, nothing: "No folder is called that. A whole path works too, such as ~/Desktop", known)
        var asked = ""
        list.offers = { [weak self, weak list] text in
            guard let self, text != asked, text.hasPrefix("/") || text.hasPrefix("~") else { return [] }
            asked = text
            lookFor(text) { all in
                // By now more may have been typed.
                if asked == text { list?.all = known + all.map { choice($0, Paths.short($0, home: home), words: [text]) } }
            }
            return []
        }
        return list
    }
    /// The folder at a typed path, if there is one, and those that it could become.
    private func lookFor(_ text: String, _ then: @escaping ([String]) -> Void) {
        let home = app.surroundings.home, here = pane.folder, whole = Paths.expand(text, from: here, home: home)
        // Where the user has not been yet macOS would ask, so it is only looked at when it is chosen.
        guard app.mayLook(into: text.hasSuffix("/") ? whole : Paths.parent(whole) ?? "/") else { return DispatchQueue.main.async { then([whole]) } }
        nonisolated(unsafe) let then = then
        Work.begin()
        DispatchQueue.global(qos: .userInitiated).async {
            let more = Paths.completions(of: text, from: here, home: home).filter { $0.hasSuffix("/") }.map { Paths.expand($0, from: here, home: home) }.filter { $0 != whole }
            let all = (AskDisk.what(whole) == .folder ? [whole] : []) + more
            DispatchQueue.main.async { MainActor.assumeIsolated { Work.end(); then(all) } }
        }
    }

    /// Asks for the password of those that have one.
    func extract(_ archives: [String], to folder: String, only: [String]? = nil, password: String? = nil) {
        let acts = acts, began = DispatchTime.now()
        changes.start(.extract(archives, to: folder, only: only, password: password), in: self) { [weak self] outcome in
            guard let self else { return }
            var rest = outcome, locked: [(path: String, isWrong: Bool)] = []
            rest.problems.removeAll { problem in
                guard case .password(let isWrong) = problem.trouble, let path = archives.first(where: { Paths.name($0) == problem.name }) else { return false }
                locked.append((path, isWrong))
                return true
            }
            let isAlone = acts == self.acts
            if locked.isEmpty || rest.count > 0 || !rest.problems.isEmpty { finished(rest, "", isAlone: isAlone, since: began) } else { showStatus() }
            for one in locked { askPassword(one.path, one.isWrong, isAsked: isAlone) { [weak self] in self?.extract([one.path], to: folder, only: only, password: $0) } }
        }
    }
    private func askPassword(_ path: String, _ isWrong: Bool, isAsked: Bool, _ then: @escaping (String) -> Void) {
        ask(.init(title: "“\(Paths.name(path))” needs a password", lines: isWrong ? [("", "That password was not right.")] : [], answers: [
            .init(title: "Extract", key: "return", check: { view in
                if view.typed.isEmpty { view.complaint = "Type the password, or Esc to leave it" }
                return !view.typed.isEmpty
            }) { view in if let view { then(view.typed) } },
            .init(title: "Cancel", key: "escape") { _ in },
        ], field: ("", "Password"), isSecret: true), isAsked: isAsked)
    }
}

private extension ArchiveKind {
    /// What it is good for, in the question.
    var note: String {
        switch self {
        case .zip: "Opens everywhere, also on Windows"
        case .tarGz: "Usual on Linux and servers"
        case .tarXz: "The smallest, but takes the longest"
        case .tar: "Everything in one file, not made smaller"
        }
    }
}
