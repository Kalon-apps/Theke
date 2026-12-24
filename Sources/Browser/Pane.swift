import BrowserCore
import FileWorker
import Foundation

@MainActor protocol PaneOwner: AnyObject {
    func pane(_ pane: Pane, changed what: Pane.Change)
    /// The user has opened this folder inside the list.
    func pane(_ pane: Pane, unfolded folder: String)
    /// One sentence for the line at the bottom.
    func pane(_ pane: Pane, says message: String)
    /// Says which folders a search may read without a question of macOS.
    var placesToLook: @Sendable (String) -> Bool { get }
}

/// One tab: a folder, its history, and the filter or search in it. It has no views of its own.
@MainActor final class Pane {
    enum State: Equatable { case reading, ready, failed(ReadError) }
    /// With `nothing` the folder was read again and has the same items; what else is known of them may be old.
    enum Change { case folder, rows, selection, nothing }
    enum Finding { case filter, search }

    weak var owner: PaneOwner?
    /// How a folder wants to be shown, if it keeps a view of its own.
    var folderView: (String) -> Remembered.FolderView? = { _ in nil }
    /// The other folder of the tab while two are side by side; only the one in use knows of the other.
    var beside: Pane?
    var onRight = false
    var sides: [Pane] { [self] + (beside.map { [$0] } ?? []) }
    /// A tab from the last time is read when it first comes to the front.
    var isUnread: Bool { state == .reading && reading == nil }
    private(set) var history: History
    private(set) var state = State.reading
    /// The items of the folder.
    private(set) var model: FolderModel
    /// The finds of a search, if there is one.
    private(set) var found: FolderModel?
    private(set) var finding: (kind: Finding, text: String)?
    private(set) var isSearching = false
    private(set) var searchReachedLimit = false
    /// Places the search did not go into, because the user has not been there yet and macOS would ask.
    private(set) var searchLeftOut: [String] = []
    /// What moving does to the selection: takes it along, makes it longer, or leaves it alone.
    enum Moving { case plain, range, marks }
    var moving = Moving.plain
    var view: Settings.View { didSet { group(); if view != .list { foldAll() } } }
    var grouping: Grouping { didSet { if grouping != oldValue { group(); owner?.pane(self, changed: .rows) } } }
    /// Headings are for list and grid; columns show folders as they are.
    private func group(_ other: FolderModel? = nil) {
        for model in other.map({ [$0] }) ?? [model] + (found.map { [$0] } ?? []) { model.setGrouping(view == .columns ? .none : grouping) }
    }
    /// The view puts its scroll position here before the tab leaves the screen, and takes it from here.
    var scroll = 0.0

    /// While folders are being measured: what was found so far.
    var measuring: (stop: StopSign, bytes: Int64)?
    private var reading: StopSign?
    private var searchStop: StopSign?
    private var watcher: FolderWatcher?
    private var lastReadTook = 0.0
    private var refreshIsPlanned = false
    private let home: String
    var searchLimit: Int
    private var searchTook = 0.0
    /// Something changed while the folder was being read.
    private var isStale = false

    init(_ folder: String, _ settings: Settings, home: String) {
        history = History(folder)
        model = FolderModel(sort: settings.sort, showHidden: settings.showHidden)
        view = settings.view
        grouping = settings.group
        self.home = home
        searchLimit = Int(settings.searchLimit)
        group()
    }

    var folder: String { history.current.folder }
    /// The archive this folder is in, if it is in one.
    var archive: String? { if case .failed(.archive(let path, _)) = state { path } else { model.listing.archive } }
    var title: String { Places.title(folder, home: home) }
    /// What the views show: the folder, or the finds.
    var shown: FolderModel { found ?? model }

    func path(_ row: Int) -> String { Paths.join(folder, shown.relativePath(row)) }
    var cursorPath: String? { shown.cursor.map(path) }
    var selectedPaths: [String] { shown.selectedRows.map(path) }
    /// The selected rows, without what is inside of another one of them.
    var chosenPaths: [String] {
        let rows = shown.selectedRows
        guard rows.count > 1, shown.listing.places.count > 1 else { return rows.map(path) }
        // What is in a chosen folder goes with it, and would be missed there if it went by itself.
        let names = rows.map(shown.relativePath), folders = Set(zip(rows, names).filter { shown.entry($0.0).flags.contains(.folder) }.map(\.1))
        return names.filter { name in
            var above = Paths.parent("/" + name) ?? "/"
            while above != "/" { if folders.contains(String(above.dropFirst())) { return false }; above = Paths.parent(above) ?? "/" }
            return true
        }.map { Paths.join(folder, $0) }
    }

    /// These go away by a change of our own.
    func willLeave(_ paths: [String]) {
        let names = paths.filter { Paths.isInside($0, folder) }.map { String($0.dropFirst(folder == "/" ? 1 : folder.count + 1)) }
        for m in [model, found] { m?.leaving.formUnion(names) }
        haveLeft = false
    }
    /// The change is over; what the next reading still shows has stayed.
    var haveLeft = false

    // MARK: Going somewhere

    /// Opens a folder. `item` gets the cursor, or else the first one. `ready` is a reading that is already there.
    func go(_ folder: String, item: String? = nil, ready: FolderModel? = nil) {
        var next = left()
        next.go(to: .init(folder, item: item))
        travel(next, ready: ready)
    }

    func back() { step(-1) }
    func forward() { step(1) }
    private func step(_ step: Int) {
        var next = left()
        if (step < 0 ? next.back() : next.forward()) != nil { travel(next, step: step) }
    }

    /// One folder up, with the cursor on the folder one came from.
    func goUp(ready: FolderModel? = nil) {
        guard let parent = Paths.parent(folder) else { return }
        go(parent, item: Paths.name(folder), ready: ready)
    }

    /// The history as it is when one leaves the folder now.
    func left() -> History {
        var h = history
        h.leave(item: model.cursor.map(model.top), scroll: scroll)
        return h
    }

    /// The old folder stays on the screen until the new one is read, but not longer than a moment.
    func travel(_ next: History, ready: FolderModel? = nil, step: Int = 0) {
        reading?.raise()
        let visit = next.current
        if let ready {
            arrive(next, ready, .ready)
            refresh()
            return
        }
        var hasArrived = false
        let own = folderView(visit.folder), sort = order(own)
        let fresh = FolderModel(sort: sort, showHidden: model.showHidden)
        group(fresh)
        let began = DispatchTime.now()
        isStale = false
        let stop = Reading.start(visit.folder, sort) { [weak self] result in
            guard let self else { return }
            self.lastReadTook = seconds(since: began)
            // The order may have been changed meanwhile, unless the folder has one of its own.
            fresh.setSort(own == nil ? self.model.sort : sort)
            fresh.setShowHidden(self.model.showHidden)
            self.group(fresh)
            switch result {
            case .success(let new):
                fresh.replace(new.listing, order: fresh.sort == sort ? new.order : nil)
                self.arrive(hasArrived ? self.history : next, fresh, .ready)
            case .failure(.missing), .failure(.notAFolder):
                // With nothing else to show, as at the start, the window says that it isn't there.
                // The Trash is there also before anything was ever thrown away.
                if hasArrived || self.state == .reading || visit.folder == Trash.inHome(self.home) { self.arrive(hasArrived ? self.history : next, fresh, .failed(.missing)); return }
                self.reading = nil
                self.owner?.pane(self, says: "There is no folder \(Paths.short(visit.folder, home: self.home))")
                // On the way back a folder that is gone is passed over.
                if step != 0 { self.history.forget(visit.folder); self.step(step) }
            case .failure(let error):
                self.arrive(hasArrived ? self.history : next, fresh, .failed(error))
            }
        }
        reading = stop
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
            guard let self, self.reading === stop else { return }
            hasArrived = true
            self.arrive(next, fresh, .reading)
        }
    }

    private func arrive(_ next: History, _ new: FolderModel, _ state: State) {
        if state != .reading { reading?.raise(); reading = nil }
        dropFinding()
        let from = folder
        stopMeasuring()
        history = next
        model = new
        opened = []
        show(folderView(folder), from: from)
        group()
        self.state = state
        moving = .plain
        scroll = next.current.scroll
        if state == .ready {
            model.setCursor(next.current.item.flatMap(model.row(named:)) ?? 0)
            watch()
        } else { watcher = nil }
        owner?.pane(self, changed: .folder)
    }

    private func order(_ own: Remembered.FolderView?) -> Sort {
        var sort = model.sort
        if let own { (sort.key, sort.reversed) = (own.sort, own.reversed) }
        return sort
    }
    private func show(_ own: Remembered.FolderView?, from: String) {
        guard let own else { return }
        // A step within the columns stays in columns, whatever the folder was last shown as.
        let isStep = view == .columns && from != folder && (Paths.parent(folder) == from || Paths.isInside(from, folder))
        if !isStep { view = own.view }
        model.setSort(order(own))
        grouping = own.group
    }

    // MARK: Staying up to date

    private func watch() {
        watcher = FolderWatcher(archive.flatMap(Paths.parent).map { [$0] } ?? [folder] + opened.map { Paths.join(folder, $0) }) { [weak self] in MainActor.assumeIsolated { self?.planRefresh() } }
    }

    /// A folder that changes all the time, or is slow to read, is not read all the time.
    private func planRefresh() {
        guard !refreshIsPlanned else { return }
        refreshIsPlanned = true
        DispatchQueue.main.asyncAfter(deadline: .now() + min(5, max(0.05, lastReadTook * 5))) { [weak self] in
            self?.refreshIsPlanned = false
            self?.refresh()
        }
    }

    /// Reads the folder again; cursor, selection and scroll position stay.
    /// `selecting` are the names of new items, which get the selection.
    func refresh(asked: Bool = false, selecting: [String] = []) {
        if !selecting.isEmpty { wanted = selecting }
        if asked {
            stopMeasuring()
            if [model, found].filter({ $0?.forgetSizes() == true }).count > 0 { owner?.pane(self, changed: .rows) }
        }
        guard reading == nil else { isStale = true; return }
        let wanted = wanted
        self.wanted = []
        let folder = folder, began = DispatchTime.now(), sort = model.sort, isOver = haveLeft, opened = opened
        if state != .ready { travel(history); return }
        if let finding, finding.kind == .search, found != nil, !isSearching, asked || searchTook < 1 { search(finding.text, again: true) }
        reading = Reading.start(folder, sort, opened: opened) { [weak self] result in
            guard let self else { return }
            self.reading = nil
            // Meanwhile a folder was opened or closed in the list.
            guard opened == self.opened else { self.wanted = wanted; self.isStale = false; return self.refresh() }
            self.lastReadTook = seconds(since: began)
            defer { if isOver, self.haveLeft { self.haveLeft = false; for m in [self.model, self.found] { m?.leaving = [] } } }
            // What was just made is looked for at once, all else in its time.
            defer { if self.isStale { self.isStale = false; if self.wanted.isEmpty { self.planRefresh() } else { self.refresh() } } }
            switch result {
            case .success(let new):
                self.keepOpened(new.listing)
                let isSame = new.listing == self.model.listing
                guard !isSame || !wanted.isEmpty else { self.owner?.pane(self, changed: .nothing); return }
                if !isSame { self.model.replace(new.listing, order: self.model.sort == sort ? new.order : nil) }
                self.select(wanted)
                self.owner?.pane(self, changed: .rows)
            case .failure(.missing), .failure(.notAFolder): self.leaveMissingFolder()
            case .failure(let error): self.arrive(self.history, FolderModel(sort: self.model.sort, showHidden: self.model.showHidden), .failed(error))
            }
        }
    }

    private func select(_ names: [String]) {
        // Reading names one by one is slow when there are many.
        let names = Set(names.prefix(5000)), rows = names.isEmpty ? [] : model.rows.indices.filter { names.contains(model.relativePath($0)) }
        guard let first = rows.first else { return }
        moving = .plain
        model.setCursor(first)
        for row in rows.dropFirst() { model.toggle(row) }
        if rows.count > 1 { model.setCursorAlone(first) }
    }
    private var wanted: [String] = []

    private func leaveMissingFolder() {
        let gone = folder
        owner?.pane(self, says: "“\(title)” is no longer there")
        DispatchQueue.global(qos: .userInitiated).async {
            let parent = AskDisk.nearestFolder(above: gone)
            DispatchQueue.main.async { [weak self] in
                MainActor.assumeIsolated { if let self, self.folder == gone { self.go(parent) } }
            }
        }
    }

    // MARK: Folders open inside the list

    /// Their paths from here, each behind the one it is in.
    private(set) var opened: [String] = []
    func canUnfold(_ row: Int) -> Bool { view == .list && found == nil && model.entry(row).flags.contains(.folder) && model.entry(row).opensAsFolder }
    func isUnfolded(_ row: Int) -> Bool { !opened.isEmpty && opened.contains(model.relativePath(row)) }

    /// The folder itself, or one that is open in it.
    func shows(folder path: String) -> Bool { path == folder || opened.contains { Paths.join(folder, $0) == path } }

    /// Shows what is in the folder of this row below it.
    func unfold(_ row: Int) {
        guard canUnfold(row), !isUnfolded(row) else { return }
        let name = model.relativePath(row), path = path(row), title = model.name(row), model = model
        Reading.start(path, model.sort) { [weak self] result in
            guard let self, self.model === model, self.view == .list, self.state == .ready, !self.opened.contains(name) else { return }
            switch result {
            case .success(let new):
                // It may be gone, with the folder it was in.
                guard model.listing.holds(folder: name) else { return }
                self.opened.append(name)
                var all = model.listing
                all.open(name, new.listing)
                model.replace(all)
                self.watch()
                self.owner?.pane(self, unfolded: path)
                self.owner?.pane(self, changed: .rows)
                if new.listing.count == 0 { self.owner?.pane(self, says: "“\(title)” is empty") }
                else if !model.showHidden, new.listing.entries.allSatisfy({ $0.flags.contains(.hidden) }) { self.owner?.pane(self, says: "“\(title)” has only hidden items") }
            case .failure(.noPermission): self.owner?.pane(self, says: "“\(title)” can't be opened: your user account or macOS doesn't allow it")
            case .failure: self.owner?.pane(self, says: "“\(title)” can't be read")
            }
        }
    }
    /// Closes the folder of this row, or the one that this row is in; the cursor goes there.
    func fold(_ row: Int) {
        guard let row = isUnfolded(row) ? row : model.rowAbove(row) else { return }
        let name = model.relativePath(row)
        // A cursor that was in it is on the folder afterwards.
        if let cursor = model.cursor, model.relativePath(cursor).hasPrefix(name + "/") { model.setCursor(row) }
        opened.removeAll { $0 == name || $0.hasPrefix(name + "/") }
        var all = model.listing
        all.close(name)
        model.replace(all)
        watch()
        owner?.pane(self, changed: .rows)
    }
    private func foldAll() {
        guard !opened.isEmpty else { return }
        if let cursor = model.cursor, model.depth(cursor) > 0, let top = model.row(named: model.top(cursor)) { model.setCursor(top) }
        opened = []
        var all = model.listing
        for folder in all.places.dropFirst() { all.close(folder) }
        model.replace(all)
        if watcher != nil { watch() }
    }
    /// What is no longer there, or can no longer be read, is closed.
    private func keepOpened(_ new: Listing) {
        let still = opened.filter(new.places.contains)
        guard still.count != opened.count else { return }
        opened = still
        watch()
    }

    func stopMeasuring() {
        measuring?.stop.raise()
        measuring = nil
    }

    // MARK: Order, hidden files

    func setSort(_ sort: Sort) {
        model.setSort(sort)
        found?.setSort(sort)
        owner?.pane(self, changed: .rows)
    }

    func setShowHidden(_ show: Bool) {
        model.setShowHidden(show)
        if model.cursor == nil { model.setCursor(0) }
        if let finding, finding.kind == .search { find(.search, finding.text) } else { owner?.pane(self, changed: .rows) }
    }

    // MARK: Filter and search

    func find(_ kind: Finding, _ text: String) {
        searchStop?.raise()
        searchStop = nil
        isSearching = false
        searchReachedLimit = false
        // What is in the files is only looked for by a search.
        let query = Query(text), kind = query.inside == nil ? kind : .search
        finding = (kind, text)
        switch kind {
        case .filter:
            found = nil
            model.setFilter(text)
        case .search:
            model.setFilter("")
            if query.acceptsAll { found = nil } else { search(text) }
        }
        owner?.pane(self, changed: .rows)
    }

    func stopFinding() {
        guard finding != nil else { return }
        dropFinding()
        owner?.pane(self, changed: .rows)
    }

    /// The tab is gone: everything under way stops.
    func close() {
        beside?.close()
        beside = nil
        owner = nil
        reading?.raise()
        reading = nil
        watcher = nil
        dropFinding()
        stopMeasuring()
    }

    private func dropFinding() {
        searchStop?.raise()
        searchStop = nil
        isSearching = false
        searchReachedLimit = false
        finding = nil
        found = nil
        model.setFilter("")
    }

    /// `again` looks for the same once more: the finds stay until all is done, with cursor and selection.
    private func search(_ text: String, again: Bool = false) {
        let stop = StopSign(), folder = folder, isInside = archive != nil, sort = model.sort, began = DispatchTime.now()
        searchStop = stop
        isSearching = true
        let results = again ? found! : FolderModel(sort: sort, showHidden: true)
        group(results)
        // The finds before stay on the screen until there are new ones.
        if found == nil { found = results }
        let options = TreeSearch.Options(showHidden: model.showHidden, limit: searchLimit, mayLook: owner?.placesToLook ?? { @Sendable _ in true })
        @Sendable func show(_ result: TreeSearch.Result, isLast: Bool) {
            let listing = result.found, limited = result.reachedLimit, leftOut = result.leftOut
            DispatchQueue.main.async {
                MainActor.assumeIsolated { [weak self] in
                    if isLast { Work.end() }
                    guard let self, !stop.isUp else { return }
                    // In the order of the finding, so that nothing jumps while more come in.
                    results.setSort(self.model.sort)
                    results.replace(listing, order: results.sort == sort ? Array(0..<Int32(listing.count)) : nil)
                    if isLast { self.searchTook = seconds(since: began) }
                    if results.cursor == nil { results.setCursor(0) }
                    self.found = results
                    self.isSearching = !isLast
                    self.searchReachedLimit = limited
                    self.searchLeftOut = leftOut
                    self.owner?.pane(self, changed: .rows)
                }
            }
        }
        Work.begin()
        DispatchQueue.global(qos: .userInitiated).async {
            var shown = DispatchTime.now()
            let result = isInside ? Inside.search(folder, Query(text), options) { !stop.isUp } : TreeSearch.run(folder, Query(text), options, goOn: { !stop.isUp }) { result in
                guard !again, seconds(since: shown) > 0.12, result.found.count > 0 else { return }
                shown = .now()
                show(result, isLast: false)
            }
            show(result, isLast: true)
        }
    }
}

func seconds(since start: DispatchTime) -> Double { Double(DispatchTime.now().uptimeNanoseconds - start.uptimeNanoseconds) / 1e9 }
