import AppKit
import BrowserCore
import FileWorker

/// Everything in a window that changes files. The worker does it; here are the questions before and the words after.
extension BrowserController {
    var changes: Changes { app.changes }

    /// Says why, if the switch in the settings is off.
    func mayChange() -> Bool {
        if look.settings.fileChanges { return true }
        let title = Settings.whyOff, how = "Turn it on in Settings\(app.keyMap.keys(for: .open_settings).first.map { " (\($0.spelled))" } ?? ""), under General"
        if status.fits(title + ". " + how) { say(title + ". " + how) } else { tell(title, how) }
        return false
    }
    /// The selected items, but not while the keys belong to the sidebar. A new name takes nothing anywhere, so there `isWhole` may be false.
    func chosen(isWhole: Bool = true) -> [String]? {
        guard mayChange() else { return nil }
        if isInSidebar { say("The sidebar has the keyboard focus" + (app.keyMap.keys(for: .switch_area).first.map { ". \($0.spelled) returns to the files" } ?? "")); return nil }
        let paths = pane.chosenPaths
        if paths.isEmpty { say("No items selected") }
        return paths.isEmpty || isWhole && holdsHidden() ? nil : paths
    }
    /// Says so if a chosen folder also holds items that the filter hides, because they would go with it unseen.
    func holdsHidden() -> Bool {
        guard let folder = pane.shown.chosenWithHidden else { return false }
        say("“\(folder)” also contains items hidden by the filter. Press Esc to show them")
        return true
    }

    /// How many items are in these folders, if that is known soon enough; else those that were seen so far. Nothing comes of it when something else was done meanwhile.
    /// And what of `paths` is held where it is, found in the same time.
    private func countAll(_ folders: [String], of paths: [String], _ then: @escaping @MainActor (_ items: Int, _ isAll: Bool, Held, [String: Worker.Identity]) -> Void) {
        let acts = acts, mayLook = app.placesToLook, until = DispatchTime.now() + 1, worker = changes.worker
        Work.begin()
        DispatchQueue.global(qos: .userInitiated).async {
            var items = 0, isAll = true
            for folder in folders {
                var seen = TreeSize()
                let all = TreeSize.of(folder, mayLook: mayLook, goOn: { .now() < until }) { seen = $0 }
                items += (all ?? seen).items
                if all == nil || all!.leftOut > 0 { isAll = false }
            }
            let (count, isWhole) = (items, isAll), held = worker.held(paths, inside: true, goOn: { .now() < until }), seen = Worker.identities(of: paths)
            DispatchQueue.main.async { MainActor.assumeIsolated { [weak self] in
                Work.end()
                guard let self, acts == self.acts, question == nil else { return }
                then(count, isWhole, held, seen)
            } }
        }
    }

    private func trash(_ paths: [String]) {
        guard look.settings.askBeforeTrash else {
            // The key pressed twice.
            guard changes.leaving != paths else { return }
            let changes = changes
            changes.leaving = paths
            return start(.trash(paths)) { _ in changes.leaving = nil }
        }
        // One question for both, unless something else was done meanwhile.
        let acts = acts
        lookUp({ $0.held(paths) }) { window, held in
            guard acts == window.acts, window.question == nil, window.renaming == nil else { return }
            window.ask(.init(title: window.title(paths, held, .trash(paths)).title, lines: window.lines(about: held, of: paths), answers: [
                .init(title: "Move to Trash", key: "return") { [weak window] _ in window?.start(.trash(paths), agreed: held) },
                .init(title: "Cancel", key: "escape") { _ in },
            ]))
        }
    }

    func change(_ command: Command) {
        // First the answer, then something new.
        guard question == nil || command == .stop_change || command == .pause_change else { return }
        // A key that is held down must not go on through all files.
        guard !isKeyHeld else { return }
        if [.paste, .move_here, .new_folder, .new_file].contains(command), look.settings.fileChanges, isInTrash(pane.folder + "/x") { return say("New items can't be created in the Trash") }
        switch command {
        case .cut_files:
            guard let paths = chosen() else { return }
            app.outside.copyFiles(paths)
            changes.setCut(paths)
            say(paths.count == 1 ? "“\(Paths.name(paths[0]))” is ready to move. Paste it where you want it" : "\(Wording.grouped(paths.count)) items are ready to move. Paste them where you want them")
        case .paste, .move_here:
            guard mayChange() else { return }
            let paths = app.outside.pastedFiles()
            if paths.isEmpty, command == .paste { return pasteContent() }
            guard !paths.isEmpty else { return say("No files to paste") }
            let isMove = command == .move_here || changes.isCut(paths)
            if isMove {
                // The key pressed twice.
                guard changes.arriving != paths else { return }
                changes.arriving = paths
            }
            let changes = changes
            start(isMove ? .move(paths, to: pane.folder) : .copy(paths, to: pane.folder)) { if isMove { changes.arriving = nil; if $0.count > 0, changes.isCut(paths) { changes.setCut(nil) } } }
        case .duplicate:
            guard let paths = chosen(), let folder = Paths.parent(paths[0]) else { return }
            guard paths.allSatisfy({ Paths.parent($0) == folder }) else { return say("The selected items are in different folders") }
            start(.copy(paths, to: folder))
        case .trash:
            guard let paths = chosen() else { return }
            // What is in the Trash already can only go for good.
            if paths.contains(where: isInTrash) { change(.delete_for_good) } else { trash(paths) }
        case .delete_for_good:
            guard let paths = chosen() else { return }
            countAll(pane.shown.chosenRows.filter { pane.shown.entry($0).flags.contains(.folder) }.map(pane.path), of: paths) { [weak self] inside, isAll, held, seen in
                guard let self else { return }
                let count = inside == 0 ? (isAll ? "" : "The contents will be deleted, too. They could not be counted.") : "Including the contents, \(isAll ? "" : "more than ")\(Wording.count(inside + paths.count, "item")) will be deleted."
                ask(.init(title: "Delete \(what(paths)) permanently?", lines: (count.isEmpty ? [] : [("", count)]) + lines(about: held, of: paths, isDeleting: true) + [("", "This can't be undone.")], answers: [
                    .init(title: "Cancel", key: "escape") { _ in },
                    .init(title: "Delete", key: "y") { [weak self] _ in self?.start(.deleteForGood(paths), agreed: held, confirmed: seen) },
                ]))
            }
        case .rename:
            guard chosen(isWhole: false) != nil, let first = pane.shown.selectedRows.first else { return }
            beginRenaming(pane.shown.cursor.flatMap { pane.shown.isSelected($0) ? $0 : nil } ?? first)
        case .new_folder: askName("New folder in “\(pane.title)”") { .newFolder(in: $0, name: $1) }
        case .new_file: askNewFile()
        case .undo, .redo:
            guard mayChange() else { return }
            let acts = acts, began = DispatchTime.now()
            changes.turn(command == .redo, in: self) { [weak self] outcome in
                guard let self else { return }
                guard let outcome else { return say(command == .redo ? "Nothing to redo" : "Nothing to undo") }
                // One that can't be undone doesn't stand in the way of those before it.
                if outcome.count == 0, !outcome.isStopped, let problem = outcome.problems.first {
                    let key = app.keyMap.keys(for: command).first.map { ". \($0.spelled) again to \(command == .redo ? "redo the next" : "undo the previous") change" } ?? ""
                    return report(command == .redo ? "Can't redo: \(outcome.title)" : "Can't undo: \(outcome.title)", (problem.name.isEmpty ? "" : "“\(problem.name)”: ") + problem.trouble.reason + key, before: outcome.title + ": ", since: began)
                }
                finished(outcome, command == .redo ? "Redone: " : "Undone: ", isAlone: acts == self.acts, since: began)
            }
        case .stop_change:
            if changes.job(of: self) != nil { changes.stop(self); say("Stopping after the current item…") }
            else if pane.measuring != nil { pane.stopMeasuring(); say("Stopped. Folders without a size were not calculated") }
        case .pause_change:
            if changes.isBusy { changes.togglePause() } else { say("No operation is running") }
        default: break
        }
    }

    func what(_ paths: [String]) -> String { paths.count == 1 ? "“\(Paths.name(paths[0]))”" : "\(Wording.grouped(paths.count)) items" }

    /// `agreed`: what the user has said yes to already. `confirmed`: what the question was about.
    func start(_ change: Change, agreed: Held = Held(), confirmed: [String: Worker.Identity] = [:], note: String? = nil, then: @escaping (Outcome) -> Void = { _ in }) {
        let acts = acts, began = DispatchTime.now(), pane = pane
        switch change {
        case .move(let paths, _), .gather(let paths, _, _), .trash(let paths), .deleteForGood(let paths): pane.willLeave(paths)
        case .rename(let path, _): pane.willLeave([path])
        case .renameMany(let all): pane.willLeave(all.map(\.path))
        case .putBack(let all): pane.willLeave(all.map(\.path))
        case .emptyTrash(let paths): pane.willLeave(paths)
        default: break
        }
        changes.start(change, agreed: agreed, confirmed: confirmed, in: self) { [weak self] outcome in
            pane.haveLeft = true
            then(outcome)
            guard let self else { return }
            var hint = ""
            if case .trash = change, outcome.problems.contains(where: { $0.trouble == .noTrash }), let key = app.keyMap.keys(for: .delete_for_good).first { hint = "\(key.spelled) deletes it permanently" }
            // With other marks a file stays where it is, and so does the selection.
            let isMoved = if case .attributes = change { false } else { true }
            finished(outcome, "", isAlone: isMoved && acts == self.acts, since: began, hint: hint, of: change)
            if let note, outcome.problems.isEmpty, !outcome.isStopped, outcome.count > 0 { say(Worker.doneTitle(outcome.title) + ". " + note) }
            if case .deleteForGood = change, outcome.isStopped { say("Stopped. The remaining items were not deleted") }
            // Made, but not to be seen.
            let name: String? = switch change { case .newFile(_, let n), .newFolder(_, let n), .fromTemplate(_, _, let n), .rename(_, let n), .gather(_, _, let n): n; default: nil }
            if let name, name.hasPrefix("."), outcome.count > 0, !look.settings.showHidden { say("“\(name)” was created, but hidden files are not shown. \(app.keyMap.keys(for: .toggle_hidden).first?.spelled ?? "View menu > Show Hidden Files") shows them") }
        }
    }

    /// Something the user must read: in the line at the bottom if it fits there and somebody is likely to look, else in a box that stays.
    private func report(_ title: String, _ text: String, before: String = "", since began: DispatchTime) {
        if seconds(since: began) < app.outside.isLong, status.fits(before + text) { say(before + text) } else { tell(title, text) }
    }
    func tell(_ title: String, _ text: String) { ask(.init(title: title, lines: [("", text)], answers: [.init(title: "OK", key: "escape") { _ in }]), isAsked: false) }

    /// Selects what is new here, if the user has done nothing else since (`isAlone`), and says in one line what was done, or in a list what wasn't.
    func finished(_ outcome: Outcome, _ before: String, isAlone: Bool, since began: DispatchTime, hint: String = "", of change: Change? = nil) {
        app.windows.forEach { $0.pane.sides.forEach { $0.refresh() }; $0.info?.read() }
        if isAlone {
            let made = outcome.results.compactMap { path -> String? in
                guard let parent = Paths.parent(path), case let folder = outcome.places[parent] ?? parent, pane.shows(folder: folder) else { return nil }
                return folder == pane.folder ? Paths.name(path) : Paths.join(String(folder.dropFirst(pane.folder == "/" ? 1 : pane.folder.count + 1)), Paths.name(path))
            }
            // What was just made is always seen, also when it doesn't fit what is being looked for.
            if let finding = pane.finding {
                let query = Query(finding.text), test = query.names, isOnlyNames = !query.needsFiles && !query.hasConditions
                if made.contains(where: { finding.kind == .search || !isOnlyNames || !test.accepts($0) }) || isNormal && finding.kind == .filter { pane.stopFinding() }
                else if finding.kind == .search, outcome.results.count == 1, let folder = Paths.parent(outcome.results[0]), !test.accepts(Paths.name(outcome.results[0])) { go(folder, item: Paths.name(outcome.results[0])) }
            }
            pane.refresh(selecting: made)
        }
        showStatus()
        let done = outcome.count == 0 ? "" : outcome.count == 1 ? "1 item completed" : "\(Wording.grouped(outcome.count)) items completed"
        if outcome.problems.count > 1 {
            let shown = outcome.problems.prefix(8).map { (name: "", text: refusal($0, change) ?? "“\(Wording.brief($0.name))”: \($0.trouble.reason)") }
            let more = outcome.problems.count - shown.count
            return ask(.init(title: "\(outcome.title): \(Wording.grouped(outcome.problems.count)) failed", lines: shown + (more > 0 ? [("", "and \(Wording.grouped(more)) more")] : []) + (done.isEmpty ? [] : [("", (outcome.count == 1 ? "The other one" : "The other \(Wording.grouped(outcome.count))") + (outcome.count == 1 ? " is done." : " are done."))]) + (hint.isEmpty ? [] : [("", hint + ".")]),
                             answers: [.init(title: "OK", key: "escape") { _ in }]), isAsked: false)
        }
        if let problem = outcome.problems.first {
            let reason = problem.trouble.reason
            let what = problem.name.isEmpty ? reason.prefix(1).uppercased() + reason.dropFirst() : "“\(problem.name)”: \(problem.trouble.reason)"
            if done.isEmpty, let sentence = refusal(problem, change) { return report(outcome.title, sentence, since: began) }
            if [.restStays, .originalStays, .partDeleted].contains(problem.trouble), done.isEmpty { return report(outcome.title, what, since: began) }
            return report(outcome.title, (outcome.isStopped && !done.isEmpty ? "Stopped at " : done.isEmpty ? "Failed. " : "") + what + (done.isEmpty ? "" : ". \(done)") + (hint.isEmpty ? "" : ". " + hint), since: began)
        }
        if outcome.isStopped { return say("Stopped. " + (done.isEmpty ? "Nothing was changed" : "\(done), the rest was not changed")) }
        if outcome.count == 0 { return say("Nothing was changed") }
        if outcome.skipped > 0 { return say("\(done), \(Wording.grouped(outcome.skipped)) skipped") }
        say(before.isEmpty ? Worker.doneTitle(outcome.title) : before + outcome.title)
    }

    // MARK: Questions

    /// Asked by the user, it comes at once. What comes by itself waits until nothing is being typed, and doesn't take the next letters for an answer.
    func ask(_ content: QuestionView.Content, isAsked: Bool = true) {
        guard question == nil, isAsked || renaming == nil else { waiting.append(content); return }
        let view = QuestionView(look, content)
        view.onAnswer = { [weak self, unowned view] answer in
            self?.takeAwayQuestion()
            answer.action(view)
            self?.askNext()
        }
        if let editor = window.firstResponder as? NSTextView, editor.isFieldEditor, let field = editor.delegate as? NSTextField {
            interrupted = (field, editor.selectedRange)
            top.isInterrupted = true
        }
        view.frame = root.bounds
        putOver(view)
        question = view
        view.takeKeys()
        if !isAsked { ignoreLetters() }
    }
    private func takeAwayQuestion() {
        question?.removeFromSuperview()
        question = nil
        window.makeFirstResponder(nil)
        top.isInterrupted = false
        // The typing goes on where it was.
        if let (field, selection) = interrupted, field.window === window {
            field.takeKeys(look)
            field.currentEditor()?.selectedRange = selection
        } else { palette?.takeKeys() }
        interrupted = nil
    }
    func askNext() {
        guard question == nil, renaming == nil, !waiting.isEmpty else { return }
        ask(waiting.removeFirst(), isAsked: false)
    }
    /// Gives every question the answer of the Escape key.
    func dropQuestions(onlyOfChange: Bool = false) {
        let all = waiting.filter { $0.isOfChange || !onlyOfChange }
        waiting.removeAll { $0.isOfChange || !onlyOfChange }
        if let view = question, view.content.isOfChange || !onlyOfChange {
            takeAwayQuestion()
            view.content.cancel(view)
        }
        all.forEach { $0.cancel(nil) }
        askNext()
    }

    /// The copy under way and those behind it, each to be stopped by itself.
    func showWaiting() {
        let lines = changes.jobs.enumerated().map { i, job in
            Choice(id: "job.\(i)", title: job.title, detail: i > 0 ? "waiting" : job.isPaused ? "paused" : "now", sign: .symbol("xmark.circle")) { [weak self] in
                self?.closeOverlays()
                self?.changes.stop(job)
            }
        }
        show(ChoiceView(look, hint: "Choose an operation to stop", nothing: "No matching operation", lines))
    }

    func askName(_ title: String, _ change: @escaping (_ folder: String, _ name: String) -> Change) {
        guard mayChange() else { return }
        let folder = pane.folder
        ask(.init(title: title, answers: [
            .init(title: "Create", key: "return", check: { [weak self] view in
                let name = view.typed
                if let trouble = Names.check(name) { view.complaint = name.isEmpty ? "Enter a name" : trouble.reason.prefix(1).uppercased() + trouble.reason.dropFirst() }
                else if self?.pane.model.row(named: name) != nil { view.complaint = "An item named “\(name)” already exists" }
                return view.complaint == nil
            }) { [weak self] view in if let view { self?.start(change(folder, view.typed)) } },
            .init(title: "Cancel", key: "escape") { _ in },
        ], field: ("", "Name")))
    }

    /// The name is taken. `answer` is called once, also when the window closes.
    func ask(_ conflict: Conflict, answer: @escaping (Conflict.Answer, Bool) -> Void) {
        func give(_ a: Conflict.Answer) -> (QuestionView?) -> Void { { answer(a, $0?.isForAll ?? false) } }
        func about(_ f: Facts) -> String {
            let w = look.settings.wording, date = w.date(UInt32(clamping: f.modified / 1_000_000_000), now: Int(Date().timeIntervalSince1970))
            return (f.kind == .file ? w.size(f.size) + ", " : f.kind == .folder ? "Folder, " : "Link, ") + "changed " + date
        }
        let isNewer = conflict.sourceFacts.modified > conflict.targetFacts.modified, isSame = conflict.sourceFacts.modified == conflict.targetFacts.modified
        var answers: [QuestionView.Answer] = [.init(title: "Keep Both", key: "b", action: give(.keepBoth))]
        if conflict.canReplace { answers.append(.init(title: "Replace", key: "r", action: give(.replace))) }
        if conflict.canMerge { answers.append(.init(title: "Merge", key: "m", action: give(.merge))) }
        answers += [.init(title: "Skip", key: "s", action: give(.skip)), .init(title: "Stop", key: "escape", action: give(.stop))]
        let folder = Paths.name(Paths.parent(conflict.target) ?? "/")
        ask(.init(title: "“\(Paths.name(conflict.target))” already exists in “\(folder)”", lines: [
            ("New", about(conflict.sourceFacts) + (isSame ? "" : isNewer ? " (newer)" : " (older)")), ("Here", about(conflict.targetFacts)),
            ("", conflict.canReplace ? "The replaced item is moved to the Trash." : "It can't be replaced safely."),
        ], answers: answers, forAll: conflict.canBeFollowed, isOfChange: true), isAsked: false)
    }

    // MARK: Renaming in its place

    private func beginRenaming(_ row: Int) {
        guard let view = active else { return }
        endRenaming()
        view.reveal(row)
        let path = pane.path(row), name = Paths.name(path)
        let field = NameField(look, name, isFolder: pane.shown.entry(row).opensAsFolder) { [weak self] new, isReturn in
            guard let self else { return true }
            if isReturn, let new, new != name, Paths.parent(path) == pane.folder, pane.model.row(named: new) != nil {
                say("An item named “\(new)” already exists. Enter another name, or press Esc to cancel")
                return false
            }
            if isReturn, let new, !new.isEmpty, let trouble = Names.check(new, was: name) {
                say(trouble.reason.prefix(1).uppercased() + trouble.reason.dropFirst() + ". Enter another name, or press Esc to cancel")
                return false
            }
            defer { afterRenaming(path, name, new) }
            return true
        }
        renaming = (field, pane.shown.name(row), path)
        view.addSubview(field)
        placeNameField()
        field.takeKeys()
    }
    private func afterRenaming(_ path: String, _ name: String, _ new: String?) {
        endRenaming()
        guard let new, new != name else { return }
        if let trouble = Names.check(new, was: name) { return say("Not renamed: " + trouble.reason) }
        start(.rename(path, to: new))
    }
    func endRenaming() {
        guard let (field, _, _) = renaming else { return }
        renaming = nil
        field.close()
        window.makeFirstResponder(nil)
        // After what the end of the renaming brings with it.
        DispatchQueue.main.async { [weak self] in self?.askNext() }
    }
    /// The rows may have moved.
    func placeNameField() {
        guard let (field, _, path) = renaming else { return }
        guard let view = active, field.superview === view, let row = view.model.selectedRows.first(where: { pane.path($0) == path }) ?? view.model.cursor.flatMap({ pane.path($0) == path ? $0 : nil }) else {
            // The rest of what is being typed must not become commands.
            ignoreLetters()
            return endRenaming()
        }
        field.frame = view.nameRect(row)
    }

    // MARK: Dragging

    /// Where something that is dropped would go, and what would happen to it.
    func drop(_ paths: [String], on folder: String?, _ offered: NSDragOperation) -> NSDragOperation {
        guard look.settings.fileChanges, let folder, !isInArchive(folder), !paths.isEmpty, !paths.contains(where: { Paths.isInside(folder, $0) }) else { return [] }
        if folder == app.surroundings.home + "/.Trash" { return paths.contains(where: isInTrash) ? [] : offered.contains(.move) ? .move : offered.contains(.generic) ? .generic : [] }
        // With Option macOS offers only copying, with Command only moving.
        let isHere = paths.allSatisfy { Paths.parent($0) == folder }
        if offered == .copy { return .copy }
        if isHere { return [] }
        let isSameDisk = paths.allSatisfy { Disk.holding($0, in: app.disks)?.path == Disk.holding(folder, in: app.disks)?.path }
        if offered.contains(.move), isSameDisk || !offered.contains(.copy) { return .move }
        if offered.contains(.generic), !offered.contains(.copy) { return .move }
        return offered.contains(.copy) ? .copy : []
    }
    func dropped(_ paths: [String], on folder: String, _ offered: NSDragOperation) -> Bool {
        let operation = drop(paths, on: folder, offered)
        guard operation != [] else { return false }
        spring.dropped()
        if folder == app.surroundings.home + "/.Trash" { trash(paths) }
        else if operation == .copy { start(.copy(paths, to: folder)) }
        else if !offered.contains(.copy) { start(.move(paths, to: folder)) }
        else {
            // Nobody has asked for moving, and a folder may be a link to another disk; only the disks know.
            Work.begin()
            DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                let isSameDisk = AskDisk.areOnOneDisk(paths, folder)
                DispatchQueue.main.async {
                    Work.end()
                    MainActor.assumeIsolated { self?.start(isSameDisk ? .move(paths, to: folder) : .copy(paths, to: folder)) }
                }
            }
        }
        return true
    }

    /// The folder that a drop on this row goes to: the folder in the row, or the one that is shown.
    func folder(in view: RowsView, at row: Int?) -> String? {
        let (pane, area) = side(of: view), isItsOwn = view === area.active(pane)
        let shown = area.columns.folder(of: view) ?? pane.folder
        if let row, view.model.entry(row).opensAsFolder { return isItsOwn ? pane.path(row) : Paths.join(shown, view.model.name(row)) }
        return isItsOwn && pane.found != nil ? nil : shown
    }

    func rows(_ view: RowsView, drag row: Int, _ event: NSEvent) {
        toDeselect = nil
        let rows: [Int], paths: [String]
        if view === active {
            if !pane.shown.isSelected(row) { pane.shown.setCursor(row); showSelection() }
            guard !holdsHidden() else { return }
            rows = pane.shown.chosenRows
            paths = pane.chosenPaths
        } else { rows = [row]; paths = [Paths.join(columns.folder(of: view) ?? pane.folder, view.model.name(row))] }
        guard !paths.isEmpty, !isInArchive(paths[0]) else { return sayTakeOut() }
        app.outside.drag(paths, view.pictures(rows), event, view)
    }
    func rows(_ view: RowsView, dragOver row: Int?, _ info: NSDraggingInfo) -> NSDragOperation {
        let paths = app.outside.files(on: info.draggingPasteboard), folder = folder(in: view, at: row)
        // Only a folder in a row can open, not the one that is shown.
        // One that is open in the list shows already what is in it.
        spring.over(row == nil || isUnfolded(view, row!) ? nil : folder.map(Spring.Target.folder), dragging: paths, in: side(of: view).pane)
        return offer(info, on: folder)
    }
    func rowsDragLeft() { dragLeft() }
    func rows(_ view: RowsView, dropAt row: Int?, _ info: NSDraggingInfo) -> Bool {
        guard let folder = folder(in: view, at: row) else { return false }
        return take(info, on: folder)
    }
    /// The Trash in the Dock leaves the work to the program that the files come from.
    func rows(_ view: RowsView, draggedToTrash paths: [String]) { if look.settings.fileChanges, !paths.contains(where: isInTrash) { trash(paths) } }
    var dragsMove: Bool { look.settings.fileChanges }
    func isCut(_ view: RowsView, _ row: Int) -> Bool {
        guard let cut = changes.cut, cut.clipboard == app.outside.clipboardState else { return false }
        let (pane, area) = side(of: view)
        return cut.paths.contains(view === area.active(pane) ? pane.path(row) : Paths.join(area.columns.folder(of: view) ?? "", view.model.name(row)))
    }
}

/// The field in which a name is changed, in its row. The letters stay exactly where they were.
@MainActor final class NameField: NSView, NSTextFieldDelegate {
    let text = NSTextField()
    /// Gets the new name, or nil, and whether it came with Return. False: go on with it.
    private var done: ((String?, Bool) -> Bool)?
    private let look: Look
    private let isFolder: Bool

    init(_ look: Look, _ name: String, isFolder: Bool, done: @escaping (String?, Bool) -> Bool) {
        (self.look, self.isFolder, self.done) = (look, isFolder, done)
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = look.color(.panel)
        layer?.borderColor = look.color(.accent)
        layer?.borderWidth = 1
        layer?.cornerRadius = 4
        text.stringValue = name
        text.isForNames()
        text.isBordered = false
        text.drawsBackground = false
        text.focusRingType = .none
        text.usesSingleLineMode = true
        text.cell?.isScrollable = true
        text.font = look.lines.font(.normal)
        text.textColor = look.palette[.text].nsColor
        text.delegate = self
        text.setAccessibilityLabel("Name")
        addSubview(text)
    }
    required init?(coder: NSCoder) { nil }
    override var isFlipped: Bool { true }
    override func setFrameSize(_ size: NSSize) {
        super.setFrameSize(size)
        let height = text.intrinsicContentSize.height, base = size.height / 2 + look.lines.font(.normal).capHeight / 2
        text.frame = CGRect(x: NameField.edge - 2, y: ((base - text.firstBaselineOffsetFromTop) * 2).rounded() / 2, width: size.width - 2 * NameField.edge + 4, height: height)
    }
    /// From the frame to the letters.
    static let edge: CGFloat = 5

    func takeKeys() {
        window?.makeFirstResponder(text)
        guard let editor = text.currentEditor() as? NSTextView else { return }
        editor.insertionPointColor = look.palette[.accent].nsColor
        editor.selectedTextAttributes = [.backgroundColor: look.palette[.accent].nsColor.withAlphaComponent(0.35)]
        // Without the ending, which is seldom meant.
        editor.selectedRange = NSRange(location: 0, length: (Names.split(text.stringValue, isFolder: isFolder).stem as NSString).length)
    }
    func close() { done = nil; removeFromSuperview() }
    /// As with Return.
    func finish() { end(text.stringValue) }
    private func end(_ name: String?, isReturn: Bool = false) {
        guard let d = done else { return }
        done = nil
        if !d(name, isReturn) { done = d }
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        switch selector {
        case #selector(insertNewline(_:)): end(text.stringValue, isReturn: true)
        case #selector(cancelOperation(_:)): end(nil)
        default: return false
        }
        return true
    }
    /// A click somewhere else takes the new name, as everywhere on the Mac.
    func controlTextDidEndEditing(_ notification: Notification) {
        guard done != nil else { return }
        DispatchQueue.main.async { [weak self] in guard let self, self.text.currentEditor() == nil else { return }; self.end(self.text.stringValue) }
    }
}
