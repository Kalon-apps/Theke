/// The rows of one folder: their order, what is on show, the cursor and the selection.
/// Views ask it for "row n". It knows nothing about windows.
public final class FolderModel {
    public private(set) var listing = Listing()
    /// Every item, in order; `sorted` is the same before it is put into groups.
    private var order: [Int32] = []
    private var sorted: [Int32] = []
    /// The items on show, in order.
    public private(set) var rows: [Int32] = []
    private var isSelected: [Bool] = []
    public private(set) var selectedCount = 0
    /// The row that keys act on.
    public private(set) var cursor: Int?
    /// What a change of our own is taking away. After it the next row is chosen, so that the same key can go on.
    public var leaving: Set<String> = []
    /// Where a selection with Shift begins.
    private var anchor: Int?

    public private(set) var sort: Sort
    public private(set) var showHidden: Bool
    public private(set) var filter = ""
    public private(set) var grouping = Grouping.none
    /// The headings of what is on show, each with the row it begins at; empty without groups.
    public private(set) var headings: [(title: String, row: Int)] = []
    /// How much was found in folders, by their path here, and when each was changed last at that time.
    private var measured: [String: (bytes: Int64, modified: UInt32)] = [:]
    /// The same for each item, -1 where nobody knows; empty until something was measured.
    private var folderSizes: [Int64] = []
    private var groups: (titles: [String], of: [Int32]) = ([], [])
    private var branches = Branches()
    /// All items that would be on show without the filter; empty if nothing is open or there is no filter.
    private var unfiltered: [Int32] = []
    /// Folders that are on show only as the way to something that fits the filter. No sweep selects them.
    private var isOnTheWay: [Bool] = []

    public init(sort: Sort = Sort(), showHidden: Bool = false) {
        self.sort = sort
        self.showHidden = showHidden
    }

    public var count: Int { rows.count }
    /// Items in the folder that are not on show because they are hidden.
    public var hiddenCount: Int { showHidden ? 0 : listing.entries.reduce(0) { $0 + ($1.flags.contains(.hidden) ? 1 : 0) } }

    /// The same folder for another place on the screen, without the filter and the selection.
    public func copy() -> FolderModel {
        let new = FolderModel(sort: sort, showHidden: showHidden)
        new.measured = measured
        new.replace(listing, order: grouping == .none ? order : nil)
        if let cursor { new.setCursor(new.row(named: relativePath(cursor))) }
        return new
    }

    // MARK: Asking for a row

    public func entry(_ row: Int) -> Entry { listing.entries[Int(rows[row])] }
    public func name(_ row: Int) -> String { listing.name(Int(rows[row])) }
    public func relativePath(_ row: Int) -> String { listing.relativePath(Int(rows[row])) }
    /// How many folders above this one are open inside the list.
    public func depth(_ row: Int) -> Int { branches.isEmpty ? 0 : branches.depth(of: Int(rows[row])) }
    /// The row of the folder this one is in, if that is open inside the list.
    public func rowAbove(_ row: Int) -> Int? {
        guard !branches.isEmpty, case let above = branches.parents[Int(rows[row])], above >= 0 else { return nil }
        return rows[..<row].lastIndex(of: above)
    }
    /// The item of the folder itself that this one is in.
    public func top(_ row: Int) -> String { listing.name(branches.top(of: Int(rows[row]))) }
    public func kind(_ row: Int) -> Kind { Kind.of(listing, Int(rows[row])) }
    public func isSelected(_ row: Int) -> Bool { isSelected[Int(rows[row])] }
    public func row(named name: String) -> Int? { rows.indices.first { relativePath($0) == name } }
    public var selectedRows: [Int] { selectedCount == 0 ? [] : rows.indices.filter { isSelected($0) } }
    /// Bytes of a file, or of a folder that was measured.
    public func size(_ row: Int) -> Int64? {
        let entry = entry(row)
        if entry.flags.contains(.folder) { return folderSizes.isEmpty || folderSizes[Int(rows[row])] < 0 ? nil : folderSizes[Int(rows[row])] }
        return entry.flags.contains(.linkToFolder) ? nil : entry.size
    }
    /// Bytes of all selected items whose size is known.
    public var selectedSize: Int64 { chosenRows.reduce(0) { $0 + (size($1) ?? 0) } }

    // MARK: Changing what is shown

    /// Puts a new reading in place of the old one. Cursor and selection stay on the items of the same name.
    /// `order` was made away from the main thread; without it the order is made here.
    public func replace(_ new: Listing, order newOrder: [Int32]? = nil) {
        let marks = Marks(self)
        listing = new
        knownKin = nil
        branches = Branches(new)
        makeGroups()
        placeSizes()
        // An order from elsewhere knows nothing of measured folders.
        let made = sort.key == .size && !folderSizes.isEmpty ? nil : newOrder
        sorted = made ?? sort.order(new, folderSizes)
        order = grouped(sorted)
        isSelected = [Bool](repeating: false, count: new.count)
        selectedCount = 0
        show()
        marks.restore(in: self)
    }

    public func setSort(_ new: Sort) {
        guard new != sort else { return }
        sort = new
        keepingItems {
            sorted = new.order(listing, folderSizes)
            order = grouped(sorted)
        }
    }

    /// Folders that were measured, by their path here. `sorts` puts them in their place, if the order is by size.
    public func addSizes(_ sizes: [String: Int64], sorts: Bool) {
        for item in listing.entries.indices where listing.entries[item].flags.contains(.folder) {
            let path = listing.relativePath(item)
            if let bytes = sizes[path] { measured[path] = (bytes, listing.entries[item].modified) }
        }
        placeSizes()
        if sorts { sortBySize() }
    }
    private func sortBySize() {
        guard sort.key == .size else { return }
        keepingItems {
            sorted = sort.order(listing, folderSizes)
            order = grouped(sorted)
        }
    }
    /// False if there were none.
    public func forgetSizes() -> Bool {
        guard !measured.isEmpty else { return false }
        (measured, folderSizes) = ([:], [])
        sortBySize()
        return true
    }
    /// A folder that was changed since is no longer known.
    private func placeSizes() {
        folderSizes = measured.isEmpty ? [] : listing.entries.indices.map { item in
            let entry = listing.entries[item]
            guard entry.flags.contains(.folder), let found = measured[listing.relativePath(item)], found.modified == entry.modified else { return -1 }
            return found.bytes
        }
    }

    public func setGrouping(_ new: Grouping) {
        guard new != grouping else { return }
        grouping = new
        keepingItems {
            makeGroups()
            order = grouped(sorted)
        }
    }

    public func setShowHidden(_ show: Bool) {
        guard show != showHidden else { return }
        showHidden = show
        keepingItems(selectsNext: false) {}
    }

    public func setFilter(_ text: String) {
        guard text != filter else { return }
        filter = text
        keepingItems {}
        if cursor == nil { setCursor(rows.indices.first { !isOnlyTheWay($0) } ?? 0) }
    }

    private func makeGroups() {
        groups = grouping.groups(listing)
        // What is in an open folder stays with it.
        if !branches.isEmpty, !groups.titles.isEmpty { groups.of = groups.of.indices.map { groups.of[branches.top(of: $0)] } }
    }

    /// The same order, but group by group, and what is in an open folder below it.
    private func grouped(_ order: [Int32]) -> [Int32] {
        guard !groups.titles.isEmpty else { return branches.arranged(order) }
        var places = [Int](repeating: 0, count: groups.titles.count + 1)
        for item in order { places[Int(groups.of[Int(item)]) + 1] += 1 }
        for i in places.indices.dropFirst() { places[i] += places[i - 1] }
        var out = order
        for item in order {
            let group = Int(groups.of[Int(item)])
            out[places[group]] = item
            places[group] += 1
        }
        return branches.arranged(out)
    }

    private func show() {
        rows = visible()
        var headings: [(String, Int)] = [], last: Int32 = -1
        if !groups.titles.isEmpty {
            for (row, item) in rows.enumerated() where groups.of[Int(item)] != last {
                last = groups.of[Int(item)]
                headings.append((groups.titles[Int(last)], row))
            }
        }
        self.headings = headings
    }

    /// The first row whose name begins with the text.
    public func row(startingWith text: String) -> Int? {
        guard !text.isEmpty, let entry = listing.filter(rows, NameTest(start: text)).first else { return nil }
        return rows.firstIndex(of: entry)
    }

    private func visible() -> [Int32] {
        var shown = order
        if !showHidden { shown = branches.without({ listing.entries[Int($0)].flags.contains(.hidden) }, shown) }
        let query = Query(filter)
        (unfiltered, isOnTheWay) = ([], [])
        guard !query.acceptsAll else { return shown }
        var found = query.names.acceptsAll ? shown : listing.filter(shown, query.names)
        if query.hasConditions { found = found.filter { query.acceptsConditions(listing, Int($0)) } }
        guard !branches.isEmpty else { return found }
        let all = branches.withFoldersAbove(found, in: shown)
        unfiltered = shown
        isOnTheWay = [Bool](repeating: false, count: listing.count)
        for item in all { isOnTheWay[Int(item)] = true }
        for item in found { isOnTheWay[Int(item)] = false }
        return all
    }

    /// Runs a change of order or filter. The cursor follows its item, and what is no longer on show is no longer selected.
    private func keepingItems(selectsNext: Bool = true, _ change: () -> Void) {
        let item = cursor.map { rows[$0] }, start = anchor.map { rows[$0] }, old = cursor
        change()
        show()
        if selectedCount > 0 {
            var kept = [Bool](repeating: false, count: isSelected.count)
            for r in rows where isSelected[Int(r)] { kept[Int(r)] = true }
            isSelected = kept
            selectedCount = kept.reduce(0) { $0 + ($1 ? 1 : 0) }
            unselectHalves()
        }
        cursor = item.flatMap { rows.firstIndex(of: $0) }
        anchor = start.flatMap { rows.firstIndex(of: $0) } ?? cursor
        if cursor == nil, let old, !rows.isEmpty {
            // Another item takes its place, and is only selected if nothing else is and one is looking for a name.
            let old = min(old, rows.count - 1), next = rows.indices[old...].first { !isOnlyTheWay($0) } ?? old
            if selectedCount > 0 || !selectsNext { setCursorAlone(next) } else { setCursor(next) }
        }
    }

    // MARK: Cursor and selection

    /// Moves the cursor and selects its row, or everything from the anchor to it.
    public func setCursor(_ row: Int?, extending: Bool = false) {
        guard let row, !rows.isEmpty else { cursor = nil; anchor = nil; deselect(); return }
        let to = min(max(0, row), rows.count - 1)
        if extending, let start = anchor ?? cursor {
            if start == to { deselect(); mark(to, true) } else { select(rows: min(start, to)...max(start, to)) }
            anchor = start
        } else {
            deselect()
            mark(to, true)
            anchor = to
        }
        cursor = to
    }

    /// Moves the cursor and leaves the selection as it is.
    public func setCursorAlone(_ row: Int) {
        guard !rows.isEmpty else { return }
        cursor = min(max(0, row), rows.count - 1)
        anchor = cursor
    }

    /// Moves by `step` rows. Without a cursor, down begins at the first row and up at the last.
    public func move(_ step: Int, extending: Bool = false) {
        guard let cursor else { setCursor(step >= 0 ? 0 : rows.count - 1); return }
        setCursor(cursor + step, extending: extending)
    }

    /// Selects or unselects one row and leaves the others alone.
    public func toggle(_ row: Int) {
        guard rows.indices.contains(row) else { return }
        let on = !isSelected(row), item = Int(rows[row])
        mark(row, on)
        if !on {
            // A folder without one of its items is not the whole folder any more.
            for above in kin.above(item) { mark(item: above, false) }
        } else if entry(row).flags.contains(.folder), rows.contains(where: { isSelected[Int($0)] && kin.above(Int($0)).contains(item) }) {
            // Some of what is in it was selected already; now all of it is.
            for r in rows.indices where !isOnlyTheWay(r) && kin.above(Int(rows[r])).contains(item) { mark(r, true) }
        }
        unselectHalves()
        cursor = row
        anchor = row
    }

    public func selectAll() { mark { _ in true } }
    public func invert() { mark(isStrict: true) { !isSelected($0) } }
    public func select(_ test: NameTest) { mark { test.accepts(name($0)) } }
    /// Selects exactly these rows, for example those under a dragged area.
    public func select(rows wanted: some Sequence<Int>) {
        deselect()
        var first: Int?, last: Int?
        for row in wanted where rows.indices.contains(row) && !isOnlyTheWay(row) {
            mark(row, true)
            first = first ?? row
            last = row
        }
        unselectHalves()
        cursor = last
        anchor = first
    }

    /// Nothing is selected; the cursor stays where it is.
    public func deselect() {
        guard selectedCount > 0 else { return }
        isSelected = [Bool](repeating: false, count: listing.count)
        selectedCount = 0
    }

    private func mark(isStrict: Bool = false, _ wanted: (Int) -> Bool) {
        let marks = rows.indices.map { !isOnlyTheWay($0) && wanted($0) }
        for row in rows.indices { mark(row, marks[row]) }
        unselectHalves(isStrict: isStrict)
    }

    private func mark(_ row: Int, _ on: Bool) { mark(item: Int(rows[row]), on) }
    private func mark(item i: Int, _ on: Bool) {
        guard isSelected[i] != on else { return }
        isSelected[i] = on
        selectedCount += on ? 1 : -1
    }

    // MARK: Folders and what is in them

    private var knownKin: Kin?
    private var kin: Kin {
        if let knownKin { return knownKin }
        let new = Kin(listing)
        knownKin = new
        return new
    }
    private func isOnlyTheWay(_ row: Int) -> Bool { !isOnTheWay.isEmpty && isOnTheWay[Int(rows[row])] }

    /// For each folder, whether something in it is selected, and whether something in it is not, on show or not.
    private func insides() -> (selected: [Bool], left: [Bool]) {
        var selected = [Bool](repeating: false, count: listing.count), left = selected
        for item in unfiltered.isEmpty ? rows : unfiltered {
            let isOn = isSelected[Int(item)]
            for above in kin.above(Int(item)) {
                // Those further up know it already.
                if isOn ? selected[above] : left[above] { break }
                if isOn { selected[above] = true } else { left[above] = true }
            }
        }
        return (selected, left)
    }
    /// A folder is no longer selected when only a part of what is in it is, so that what is marked is what is meant.
    /// Chosen by itself it stays, unless `isStrict`.
    private func unselectHalves(isStrict: Bool = false) {
        guard selectedCount > 0, !kin.isEmpty else { return }
        let (selected, left) = insides()
        for item in isSelected.indices where isSelected[item] && left[item] && (isStrict || selected[item]) { mark(item: item, false) }
    }

    /// The one place that turns the selection into what an action gets: the selected rows, without what is in a selected folder,
    /// because that goes with it. A folder of which only a part is selected does not count.
    public var chosenRows: [Int] {
        let selected = selectedRows
        guard selected.count > 1, !kin.isEmpty else { return selected }
        let (some, left) = insides()
        func counts(_ item: Int) -> Bool { isSelected[item] && !(some[item] && left[item]) }
        return selected.filter { row in
            let item = Int(rows[row])
            return counts(item) && !kin.above(item).contains(where: counts)
        }
    }
    /// A folder that is chosen although the filter hides something in it. Nobody can want that without seeing it.
    public var chosenWithHidden: String? {
        guard !unfiltered.isEmpty, selectedCount > 0 else { return nil }
        var isShown = [Bool](repeating: false, count: listing.count), chosen = isShown
        for item in rows { isShown[Int(item)] = true }
        for row in chosenRows { chosen[Int(rows[row])] = true }
        for item in unfiltered where !isShown[Int(item)] { if let folder = kin.above(Int(item)).first(where: { chosen[$0] }) { return listing.name(folder) } }
        return nil
    }

    /// What the cursor and the selection stood on, to find it again in a new reading.
    private struct Marks {
        let old: Listing
        let rows: [Int32]
        let cursor: Int?
        let anchor: Int?
        let selected: Set<String>

        init(_ m: FolderModel) {
            old = m.listing
            rows = m.rows
            cursor = m.cursor
            anchor = m.anchor
            selected = Set(m.selectedRows.map(m.relativePath))
        }

        func restore(in m: FolderModel) {
            m.cursor = nil
            m.anchor = nil
            guard cursor != nil || !selected.isEmpty else { return }
            var place: [String: Int] = [:]
            place.reserveCapacity(m.rows.count)
            for row in m.rows.indices { place[m.relativePath(row)] = row }
            func now(_ row: Int) -> Int? { place[old.relativePath(Int(rows[row]))] }
            for name in selected { if let row = place[name] { m.mark(row, true) } }
            m.unselectHalves()
            m.anchor = anchor.flatMap(now)
            if let cursor {
                m.cursor = now(cursor)
                if m.cursor == nil {
                    // The item is gone: the cursor goes to the next one that is still there, or else to the one before.
                    let next = rows[cursor...].indices.lazy.compactMap(now).first ?? rows[..<cursor].indices.reversed().lazy.compactMap(now).first
                    m.cursor = next ?? (m.rows.isEmpty ? nil : 0)
                    let isOwn = m.leaving.contains(old.relativePath(Int(rows[cursor])))
                    // If it went by itself, nobody has chosen the next one.
                    if isOwn, m.selectedCount == 0, let row = m.cursor { m.mark(row, true) }
                }
            }
            if m.anchor == nil { m.anchor = m.cursor }
        }
    }
}
