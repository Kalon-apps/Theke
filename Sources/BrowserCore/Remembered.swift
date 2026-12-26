import Foundation

/// What was changed with the mouse or a key, together with the setting it was changed from. When that
/// line of config.toml changes later, the file wins again.
public struct Kept<Value: Codable & Equatable & Sendable>: Codable, Equatable, Sendable {
    var value: Value
    var instead: Value
}

/// What the program remembers by itself between two starts.
public struct Remembered: Codable, Equatable, Sendable {
    public struct Frame: Codable, Equatable, Sendable {
        public var x, y, width, height: Double
        public init(x: Double, y: Double, width: Double, height: Double) { (self.x, self.y, self.width, self.height) = (x, y, width, height) }
    }

    public var frame: Frame?
    /// Folders of the tabs of the window that was closed last, and which one was in front.
    public var tabs: [String] = []
    public var frontTab = 0
    /// Places for which macOS asks, and where the user has been.
    public var entered: Set<String>?
    /// Folders that were visited, the latest first.
    public var recent: [String]?
    /// Files that were opened from here, the last one first.
    public var recentFiles: [String]?
    /// Addresses, the last one first.
    public var servers: [String]?
    /// The user's own tags, as macOS writes them, the last one first.
    public var tags: [String]?

    /// How one folder is shown, if each folder keeps its own.
    public struct FolderView: Codable, Equatable, Sendable {
        public var folder: String
        public var view: Settings.View
        public var sort: Sort.Key
        public var reversed: Bool
        public var group: Grouping
        public init(_ folder: String, view: Settings.View, sort: Sort.Key, reversed: Bool, group: Grouping) {
            (self.folder, self.view, self.sort, self.reversed, self.group) = (folder, view, sort, reversed, group)
        }
    }
    /// The one that was changed last is at the end.
    private var folders: [FolderView]?
    public static let mostFolders = 300

    public func view(of folder: String) -> FolderView? { folders?.last { $0.folder == folder } }
    /// The oldest go when there are too many.
    public mutating func keep(_ view: FolderView) {
        forget(view.folder)
        folders = Array((folders ?? []).suffix(Remembered.mostFolders - 1)) + [view]
    }
    public mutating func forget(_ folder: String) { folders?.removeAll { $0.folder == folder } }

    private var sidebar: Kept<Bool>?
    private var preview: Kept<Bool>?
    private var hidden: Kept<Bool>?
    private var view: Kept<Settings.View>?
    private var sort: Kept<Sort>?
    private var group: Kept<Grouping>?
    private var numbers: [String: Kept<Double>] = [:]
    private var columns: Kept<[Settings.Column]>?

    public init() {}

    public mutating func visit(_ folder: String) {
        guard recent?.first != folder else { return }
        recent = Array(([folder] + (recent ?? []).filter { $0 != folder }).prefix(50))
    }

    public mutating func opened(_ file: String) { recentFiles = Array(([file] + (recentFiles ?? []).filter { $0 != file }).prefix(50)) }

    /// The settings with everything on top that was changed by hand since.
    public func apply(to settings: Settings) -> Settings {
        func now<T>(_ kept: Kept<T>?, _ setting: T) -> T { kept?.instead == setting ? kept!.value : setting }
        var s = settings
        s.sidebar = now(sidebar, s.sidebar)
        s.preview = now(preview, s.preview)
        s.showHidden = now(hidden, s.showHidden)
        s.view = now(view, s.view)
        let sort = now(self.sort, s.sort)
        s.sortBy = sort.key
        s.sortReversed = sort.reversed
        s.group = now(group, s.group)
        s.sidebarWidth = now(numbers["sidebar"], s.sidebarWidth)
        s.previewWidth = now(numbers["preview"], s.previewWidth)
        s.millerWidth = now(numbers["columns"], s.millerWidth)
        s.gridSize = now(numbers["grid"], s.gridSize)
        s.fontSize = now(numbers["font"], s.fontSize)
        s.columns = now(columns, s.columns)
        for (column, width) in s.widths { s.widths[column] = now(numbers[column.rawValue], width) }
        return s
    }

    /// Keeps the differences between what is on show and what the file says.
    public mutating func keep(_ shown: Settings, over file: Settings) {
        func kept<T>(_ value: T, _ setting: T) -> Kept<T>? { value == setting ? nil : Kept(value: value, instead: setting) }
        sidebar = kept(shown.sidebar, file.sidebar)
        preview = kept(shown.preview, file.preview)
        hidden = kept(shown.showHidden, file.showHidden)
        view = kept(shown.view, file.view)
        sort = kept(shown.sort, file.sort)
        group = kept(shown.group, file.group)
        columns = kept(shown.columns, file.columns)
        numbers = [:]
        numbers["sidebar"] = kept(shown.sidebarWidth, file.sidebarWidth)
        numbers["preview"] = kept(shown.previewWidth, file.previewWidth)
        numbers["columns"] = kept(shown.millerWidth, file.millerWidth)
        numbers["grid"] = kept(shown.gridSize, file.gridSize)
        numbers["font"] = kept(shown.fontSize, file.fontSize)
        for (column, width) in shown.widths { numbers[column.rawValue] = kept(width, file.widths[column] ?? width) }
    }

    /// A damaged file is as good as none.
    public static func load(_ data: Data?) -> Remembered { data.flatMap { try? JSONDecoder().decode(Remembered.self, from: $0) } ?? Remembered() }

    public func data() -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return (try? encoder.encode(self)) ?? Data()
    }
}
