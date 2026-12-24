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
    public var selectedSize: Int64 { selectedRows.reduce(0) { $0 + (size($1) ?? 0) } }

    // MARK: Changing what is shown

    /// Puts a new reading in place of the old one. Cursor and selection stay on the items of the same name.
    /// `order` was made away from the main thread; without it the order is made here.
    public func replace(_ new: Listing, order newOrder: [Int32]? = nil) {
        let marks = Marks(self)
        listing = new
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
        if cursor == nil { setCursor(0) }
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
        guard !query.acceptsAll else { return shown }
        var found = query.names.acceptsAll ? shown : listing.filter(shown, query.names)
        if query.hasConditions { found = found.filter { query.acceptsConditions(listing, Int($0)) } }
        return branches.withFoldersAbove(found, in: shown)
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
        }
        cursor = item.flatMap { rows.firstIndex(of: $0) }
        anchor = start.flatMap { rows.firstIndex(of: $0) } ?? cursor
        if cursor == nil, let old, !rows.isEmpty {
            // Another item takes its place, and is only selected if nothing else is and one is looking for a name.
            if selectedCount > 0 || !selectsNext { setCursorAlone(old) } else { setCursor(old) }
        }
    }

    // MARK: Cursor and selection

    /// Moves the cursor and selects its row, or everything from the anchor to it.
    public func setCursor(_ row: Int?, extending: Bool = false) {
        guard let row, !rows.isEmpty else { cursor = nil; anchor = nil; deselect(); return }
        let to = min(max(0, row), rows.count - 1)
        if extending, let start = anchor ?? cursor {
            select(min(start, to)...max(start, to))
            anchor = start
        } else {
            select(to...to)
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
        mark(row, !isSelected(row))
        cursor = row
        anchor = row
    }

    public func selectAll() { mark { _ in true } }
    public func invert() { mark { !isSelected($0) } }
    public func select(_ test: NameTest) { mark { test.accepts(name($0)) } }
    /// Selects exactly these rows, for example those under a dragged area.
    public func select(rows wanted: some Sequence<Int>) {
        deselect()
        var first: Int?, last: Int?
        for row in wanted where rows.indices.contains(row) {
            mark(row, true)
            first = first ?? row
            last = row
        }
        cursor = last
        anchor = first
    }

    /// Nothing is selected; the cursor stays where it is.
    public func deselect() {
        guard selectedCount > 0 else { return }
        isSelected = [Bool](repeating: false, count: listing.count)
        selectedCount = 0
    }

    private func select(_ wanted: ClosedRange<Int>) {
        deselect()
        for row in wanted.clamped(to: 0...max(0, rows.count - 1)) where rows.indices.contains(row) { mark(row, true) }
    }

    private func mark(_ wanted: (Int) -> Bool) {
        let marks = rows.indices.map(wanted)
        for row in rows.indices { mark(row, marks[row]) }
    }

    private func mark(_ row: Int, _ on: Bool) {
        let i = Int(rows[row])
        guard isSelected[i] != on else { return }
        isSelected[i] = on
        selectedCount += on ? 1 : -1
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
