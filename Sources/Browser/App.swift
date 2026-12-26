import AppKit
import BrowserCore
import FileWorker

/// The program: its settings, colours, pins and disks, and all its windows.
@MainActor final class App: NSObject, NSApplicationDelegate {
    let surroundings: Surroundings
    private let own: OwnFiles
    /// As config.toml says.
    private(set) var file = Settings()
    /// false while config.toml could never be read, so nothing can be compared with it.
    private var isFileKnown = false
    /// With everything on top that was changed by hand.
    private(set) var settings = Settings()
    private(set) var colorsFile = ColorChoice()
    /// Only read while its colours are worn.
    private(set) var kalon: Kalon?
    private var palette = PalettePair.own
    private(set) var keyMap = KeyMap()
    /// From commands.toml; with a mistake in it, what it said before.
    private(set) var ownCommands: [OwnCommand] = []
    /// An open menu has the old colours and may belong to the old settings.
    private(set) var look: Look { didSet { if look.palette != oldValue.palette || look.settings != oldValue.settings { popUpMenu?.close() } } }
    var popUpMenu: PopUpMenu?
    private(set) var pins = Pins()
    private(set) var disks: [Disk] = []
    /// The mistake in config.toml or colors.toml, until it is mended.
    private(set) var warning: String?
    /// Nothing can be written into config.toml while there is a mistake in it.
    private(set) var isConfigWrong = false
    private(set) var windows: [BrowserController] = []
    private(set) var settingsWindow: SettingsController?
    var closedTabs: [History.Visit] = [] { didSet { if closedTabs.count > 16 { closedTabs.removeFirst() } } }
    private var remembered = Remembered()
    private var watcher: FolderWatcher?
    private var saveTimer: Timer?
    private var appearanceWatch: NSKeyValueObservation?
    /// Pictures and measurements leave nothing behind.
    private let keepsState: Bool
    let outside: Outside
    private(set) lazy var changes = Changes(self)
    /// For pictures: light or dark, whatever macOS is set to.
    private let forcedDark: Bool?

    init(_ surroundings: Surroundings, _ outside: Outside, keepsState: Bool = true, forcedDark: Bool? = nil) {
        self.surroundings = surroundings
        self.outside = outside
        self.keepsState = keepsState
        self.forcedDark = forcedDark
        own = OwnFiles(surroundings)
        look = Look(Settings(), .dark)
        super.init()
        if keepsState { remembered = Remembered.load(own.read(.state)) }
        readFiles()
        appearanceWatch = NSApplication.shared.observe(\.effectiveAppearance) { [weak self] _, _ in MainActor.assumeIsolated { self?.appearanceChanged() } }
    }

    /// Windows that are about to open for paths that were given.
    private var opening = 0

    // MARK: Start and end

    func applicationWillFinishLaunching(_ notification: Notification) {
        NSApp.mainMenu = makeMainMenu()
        NSApp.registerServicesMenuSendTypes(BrowserWindow.sent, returnTypes: [])
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        if windows.isEmpty, opening == 0 { openFirstWindow() }
        NSApp.activate()
        watchFiles()
        readDisks()
        changes.recover()
        for name in [NSWorkspace.didMountNotification, NSWorkspace.didUnmountNotification, NSWorkspace.didRenameVolumeNotification] {
            NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(disksChanged), name: name, object: nil)
        }
    }

    /// Where a new window begins without being asked for a folder.
    func openFirstWindow() {
        switch settings.startIn {
        case "last" where !remembered.tabs.isEmpty: openWindow(remembered.tabs, front: remembered.frontTab)
        case "home", "last": openWindow([surroundings.home])
        default: openWindow([Paths.expand(settings.startIn, from: surroundings.home, home: surroundings.home)])
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
    /// The windows that said a moment ago that something in them is not done.
    private var warned: Set<ObjectIdentifier> = []
    /// Whether this window may close, or without one the whole program. The first time, each window in which something
    /// is still being copied says so and stays; asked again, it stops after the item at hand.
    func mayEnd(_ window: BrowserController? = nil) -> Bool {
        let busy = (window.map { [$0] } ?? windows).filter { (changes.job(of: $0) != nil || $0.awaited > 0) && !warned.contains(ObjectIdentifier($0)) }
        for one in busy {
            let id = ObjectIdentifier(one)
            warned.insert(id)
            DispatchQueue.main.asyncAfter(deadline: .now() + 6) { [weak self] in self?.warned.remove(id) }
            if let job = changes.job(of: one) { one.say("“\(job.title)” is still running. Close it again to stop") } else {
                one.say("Another app is still sending files. Close it again to cancel")
            }
        }
        return busy.isEmpty
    }
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard changes.isBusy || !passing.isEmpty else { return .terminateNow }
        guard windows.isEmpty || mayEnd() else { return .terminateCancel }
        guard changes.isBusy else { return .terminateNow }
        changes.stopAll { NSApp.reply(toApplicationShouldTerminate: true) }
        return .terminateLater
    }
    /// Folders into which other programs still write what was dropped.
    var passing: [String: Landing] = [:]
    func applicationWillTerminate(_ notification: Notification) {
        passing.values.forEach { $0.takeAway() }
        if let last = windows.last { keepTabs(last) }
        save()
    }
    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool { true }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if !hasVisibleWindows { windows.first?.window.makeKeyAndOrderFront(nil) }
        return false
    }
    /// Folders and files from other programs, or from a second start with a path.
    func application(_ application: NSApplication, open urls: [URL]) { urls.filter(\.isFileURL).forEach { open($0.path) } }

    func open(_ asked: String) {
        // Even asking what a path is can take long on a network disk.
        opening += 1
        DispatchQueue.global(qos: .userInitiated).async {
            let what = AskDisk.what(asked), isFile = what == .file, path = what == .nothing ? asked : AskDisk.written(asked)
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self.opening -= 1
                    if isFile, let folder = Paths.parent(path) { self.openWindow([folder], item: Paths.name(path)) } else { self.openWindow([Paths.clean(path)]) }
                }
            }
        }
    }

    // MARK: Windows

    @discardableResult func openWindow(_ folders: [String], front: Int = 0, item: String? = nil, size: NSSize? = nil) -> BrowserController {
        let frame = remembered.frame.map { NSRect(x: $0.x, y: $0.y, width: $0.width, height: $0.height) }
        let before = windows.last?.window.frame
        let controller = BrowserController(self, folders: folders, front: front, item: item, size: size ?? before?.size ?? frame?.size ?? NSSize(width: 1120, height: 700))
        windows.append(controller)
        guard outside.showsWindows else { return controller }
        if let before { controller.window.setFrameTopLeftPoint(NSPoint(x: before.minX + 24, y: before.maxY - 24)) }
        else if let frame, NSScreen.screens.contains(where: { $0.visibleFrame.intersection(frame).width > 200 && $0.visibleFrame.intersection(frame).height > 100 }) { controller.window.setFrame(frame, display: false) }
        else { controller.window.center() }
        controller.window.makeKeyAndOrderFront(nil)
        return controller
    }

    func closed(_ controller: BrowserController) {
        keepTabs(controller)
        windows.removeAll { $0 === controller }
        if windows.isEmpty { settingsWindow?.window.close() }
        saveSoon()
    }

    /// The window in front, for the menus.
    var frontWindow: BrowserController? { windows.first { $0.window.isKeyWindow } ?? windows.first { $0.window.isMainWindow } ?? windows.last }
    func run(_ command: Command) {
        // The files behind the settings are left alone.
        if let settingsWindow, settingsWindow.window.isKeyWindow { settingsWindow.run(command) } else { frontWindow?.run(command) }
    }

    func openSettings() {
        let new = settingsWindow ?? SettingsController(self)
        settingsWindow = new
        if outside.showsWindows { new.window.makeKeyAndOrderFront(nil) }
    }
    func settingsClosed() { settingsWindow = nil }

    // MARK: Settings, colours and pins

    private func text(_ path: String) -> String? { FileManager.default.contents(atPath: path).map { String(decoding: $0, as: UTF8.self) } }

    /// Reads all three files. One with a mistake keeps what it said before.
    private func readFiles() {
        warning = nil
        isConfigWrong = false
        do { file = try Settings.parse(text(surroundings.configFile) ?? ""); isFileKnown = true } catch { warning = "config.toml: \(error)"; isConfigWrong = true }
        do { colorsFile = try ColorChoice.parse(text(surroundings.colorsFile) ?? "") } catch {
            warning = warning ?? "colors.toml, \(error)"
        }
        pins = Pins(text(surroundings.pinsFile) ?? "")
        settings = remembered.apply(to: file)
        if !settings.recentPlaces, remembered.recent != nil || remembered.recentFiles != nil { forgetRecent() }
        keyMap = settings.keyMap
        readPalette()
        look = makeLook()
        do { ownCommands = try OwnCommand.parse(text(surroundings.commandsFile) ?? "", home: surroundings.home, taken: keyMap) } catch {
            warning = warning ?? "commands.toml, \(error)"
        }
    }

    private func readPalette() {
        if settings.palette == "auto" { kalon = readKalon() } else { kalon = nil }
        switch settings.palette {
        case "auto": palette = kalon?.palette ?? .own
        case Product.command: palette = .own
        case let name:
            if let found = findPalette(name) { palette = found } else { palette = .own; warning = warning ?? "config.toml: there is no color theme “\(name)”" }
        }
    }
    func readKalon() -> Kalon? { do { return try Kalon.read(home: surroundings.home) } catch { return kalon } }
    func findPalette(_ name: String) -> PalettePair? { PalettePair.named(name) ?? own.palette(name) }
    var ownPalettes: [String] { own.palettes() }

    private func makeLook() -> Look {
        let isDark: Bool
        switch settings.appearance {
        case .light: isDark = false
        case .dark: isDark = true
        case .auto: isDark = colorsFile.isDark ?? kalon?.isDark ?? forcedDark ?? (NSApp?.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua)
        }
        var colors = colorsFile.apply(to: isDark ? palette.dark : palette.light, dark: isDark)
        if let accent = RGBA(hex: settings.accent) { colors.wear(accent) }
        return Look(settings, settings.colors.apply(to: colors, dark: isDark))
    }

    /// Reads the files again and shows what is different.
    func filesChanged() {
        let before = (settings, look.palette, pins, warning, file.keys), watched = watched
        readFiles()
        if before.0 == settings, before.1 == look.palette, before.4 == file.keys {
            if before.2 != pins { windows.forEach { $0.updatePlaces() } }
            if before.3 != warning { windows.forEach { $0.layout(); $0.showStatus() } }
        } else {
            NSApp.mainMenu = makeMainMenu()
            windows.forEach { $0.apply(before.0, keepsSheets: before.0 == settings) }
        }
        settingsWindow?.show()
        if watcher != nil, watched != self.watched { watchFiles() }
    }

    /// macOS went from light to dark or back.
    func appearanceChanged() {
        guard settings.appearance == .auto, forcedDark == nil else { return }
        let new = makeLook()
        guard new.palette != look.palette else { return }
        look = new
        windows.forEach { $0.apply(settings, keepsSheets: true) }
        settingsWindow?.show()
    }

    /// The files that say how everything looks.
    private var watched: [String] {
        [surroundings.configFile, surroundings.colorsFile, surroundings.pinsFile, surroundings.commandsFile, surroundings.palettesFolder + "/x.json"] + (settings.palette == "auto" ? Kalon.files(home: surroundings.home, kalon) : [])
    }
    func watchFiles() {
        // The folder may not be there yet, so the nearest one above it that exists is watched, too.
        var folder = surroundings.settingsFolder
        if AskDisk.what(folder) == .nothing { folder = AskDisk.nearestFolder(above: folder) }
        var folders = [folder]
        // Settings are often links into another folder; a change there counts as well.
        for path in watched { folders += [Paths.parent(path)!] + (AskDisk.realPath(path).flatMap(Paths.parent).map { [$0] } ?? []) }
        let isComplete = folder == surroundings.settingsFolder
        watcher = FolderWatcher(Array(Set(folders)), latency: 0.1) { [weak self] in
            MainActor.assumeIsolated {
                self?.filesChanged()
                if !isComplete { self?.watchFiles() }
            }
        }
    }

    // MARK: Changes from the settings window

    /// One line of config.toml: what it shall say, or nil for the usual value.
    struct Edit: Equatable { let section: String, name: String, value: String? }
    /// Why it couldn't be written, in words for the window.
    struct Refusal: Error { let why: String }

    /// Writes into config.toml and shows it at once. Returns the edits that take it back. Nothing else in the file changes,
    /// and a file with a mistake, or one that can't be read, is left as it is.
    func set(_ edits: [Edit]) throws(Refusal) -> [Edit] {
        defer { filesChanged() }
        let isThere = FileManager.default.fileExists(atPath: surroundings.configFile)
        guard let old = isThere ? own.read(.config).flatMap({ String(data: $0, encoding: .utf8) }) : Guides.startingFile() else { throw Refusal(why: "config.toml can't be read. Nothing was changed.") }
        do {
            var new = old
            for edit in edits { new = try ConfigEdit.set(new, edit.section, edit.name, to: edit.value) }
            let now = try Settings.parse(new)
            try own.write(.config, Data(new.utf8))
            // What was changed by hand earlier no longer counts for these lines, but for all others.
            var shown = settings
            for row in SettingRow.all where edits.contains(where: { $0.section == row.section && $0.name == row.name }) { _ = row.take(row.write(now), into: &shown) }
            remembered.keep(shown, over: now)
            saveSoon()
        } catch let mistakes as Mistakes {
            throw Refusal(why: "config.toml: \(mistakes). Nothing was changed.")
        } catch let error as ConfigEdit.NotPossible {
            throw Refusal(why: "Line \(error.line) of config.toml can only be edited in the file itself.")
        } catch { throw Refusal(why: "config.toml can't be saved. Nothing was changed.") }
        if !isThere { watchFiles() }
        return edits.reversed().map { Edit(section: $0.section, name: $0.name, value: isThere ? ConfigEdit.value(old, $0.section, $0.name) : nil) }
    }

    /// Shows a value while it is still being dragged, without writing it.
    func tryOut(_ row: SettingRow, _ value: String) {
        let before = settings
        guard row.take(value, into: &settings), settings != before else { return }
        look = makeLook()
        windows.forEach { $0.apply(before) }
        settingsWindow?.show()
    }

    /// A width was dragged: all windows follow, and it is remembered.
    func change(_ change: (inout Settings) -> Void) {
        change(&settings)
        look.settings = settings
        windows.forEach { $0.applyWidths() }
        keepByHand()
    }

    /// The size of the text was changed by hand: all windows are drawn again with it.
    func changeText(_ change: (inout Settings) -> Void) {
        let before = settings
        change(&settings)
        look = makeLook()
        keepByHand()
        windows.forEach { $0.apply(before) }
    }

    /// A choice in one window that new windows begin with.
    func prefer(_ change: (inout Settings) -> Void) {
        change(&settings)
        look.settings = settings
        keepByHand()
    }

    /// How a folder is shown: its own way or else the usual one. Nil while folders keep no views of their own.
    func folderView(_ folder: String) -> Remembered.FolderView? {
        guard settings.rememberPerFolder else { return nil }
        return remembered.view(of: folder) ?? .init(folder, view: settings.view, sort: settings.sortBy, reversed: settings.sortReversed, group: settings.group)
    }
    func keep(_ view: Remembered.FolderView) {
        remembered.keep(view)
        saveSoon()
    }
    /// false if it had none.
    func forgetView(of folder: String) -> Bool {
        guard remembered.view(of: folder) != nil else { return false }
        remembered.forget(folder)
        saveSoon()
        return true
    }
    func hasOwnView(_ folder: String) -> Bool { settings.rememberPerFolder && remembered.view(of: folder) != nil }

    func openSettingsFile() {
        do { try own.createConfigIfMissing() } catch { frontWindow?.say("The settings file can't be created"); return }
        watchFiles()
        let url = URL(fileURLWithPath: surroundings.configFile)
        // Few programs say that they open .toml, so a text editor stands in.
        let program = NSWorkspace.shared.urlForApplication(toOpen: url) ?? NSWorkspace.shared.urlForApplication(toOpen: .plainText)
        guard let program else { frontWindow?.say("No app could open config.toml"); return }
        outside.open(url, with: program) { _, _ in }
    }

    func togglePin(_ folder: String) -> Bool { changePins { $0.toggle(folder, home: surroundings.home) } }

    /// false if it couldn't be written.
    func changePins(_ change: (inout Pins) -> Void) -> Bool {
        // The file may have been changed by hand a moment ago. If it is there but can't be read, it must not be replaced.
        let now = FileManager.default.contents(atPath: surroundings.pinsFile).flatMap { String(data: $0, encoding: .utf8) }
        guard now != nil || !FileManager.default.fileExists(atPath: surroundings.pinsFile) else { return false }
        var new = Pins(now ?? "")
        change(&new)
        do { try own.write(.pins, Data(new.text.utf8)) } catch { return false }
        pins = new
        windows.forEach { $0.updatePlaces() }
        return true
    }

    /// macOS asks the user when a program looks into some folders. It shall ask when the user goes there, and not
    /// because the cursor passes by.
    func mayLook(into folder: String) -> Bool {
        Places.askedFor(folder, home: surroundings.home).map { remembered.entered?.contains($0) == true } ?? true
    }
    var placesToLook: @Sendable (String) -> Bool {
        let home = surroundings.home, entered = remembered.entered ?? []
        return { Places.askedFor($0, home: home).map(entered.contains) ?? true }
    }
    func entered(_ folder: String) {
        guard let place = Places.askedFor(folder, home: surroundings.home), remembered.entered?.contains(place) != true else { return }
        remembered.entered = (remembered.entered ?? []).union([place])
        saveSoon()
    }

    /// What was read of archives goes when no tab is in one any more.
    func forgetArchives() { if !looksIntoArchives { Inside.forget() } }
    var looksIntoArchives: Bool { windows.contains { $0.panes.contains { $0.archive != nil || $0.beside?.archive != nil } } }

    // MARK: Recent places

    var recent: [String] { settings.recentPlaces ? remembered.recent ?? [] : [] }
    func visited(_ folder: String) {
        guard settings.recentPlaces, remembered.recent?.first != folder else { return }
        remembered.visit(folder)
        saveSoon()
    }
    var recentFiles: [String] { settings.recentPlaces ? remembered.recentFiles ?? [] : [] }
    func opened(_ file: String) {
        guard settings.recentPlaces else { return }
        remembered.opened(file)
        saveSoon()
    }
    func forgetRecent() {
        remembered.recent = nil
        remembered.recentFiles = nil
        saveSoon()
    }
    /// Servers one has been connected to, the last one first.
    var servers: [String] {
        get { remembered.servers ?? [] }
        set { remembered.servers = newValue.isEmpty ? nil : newValue; saveSoon() }
    }

    /// The user's own tags that were given here, the last one first.
    var ownTags: [Tag] {
        get { (remembered.tags ?? []).map(Tag.init(written:)) }
        set { remembered.tags = newValue.isEmpty ? nil : newValue.prefix(50).map(\.written); saveSoon() }
    }

    // MARK: Disks

    @objc private func disksChanged() {
        readDisks()
        // One that is back may still have something half done on it.
        changes.recover()
    }
    func readDisks() {
        Work.begin()
        DispatchQueue.global(qos: .utility).async {
            let disks = Disk.all()
            DispatchQueue.main.async { [weak self] in
                Work.end()
                self?.show(disks)
            }
        }
    }

    func show(_ new: [Disk]) {
        guard new != disks else { return }
        disks = new
        windows.forEach { $0.updatePlaces() }
    }

    // MARK: What is remembered

    func rememberFrame(_ window: NSWindow) {
        guard window.isVisible, !window.styleMask.contains(.fullScreen) else { return }
        let f = window.frame
        remembered.frame = .init(x: f.minX, y: f.minY, width: f.width, height: f.height)
        saveSoon()
    }
    private func keepTabs(_ controller: BrowserController) {
        remembered.tabs = controller.panes.map(\.folder)
        remembered.frontTab = controller.front
    }
    /// A choice made by hand is noted at once: reading the files again within the next second would take it back.
    private func keepByHand() {
        if isFileKnown { remembered.keep(settings, over: file) }
        saveSoon()
    }
    private func saveSoon() {
        guard keepsState, saveTimer == nil else { return }
        saveTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: false) { [weak self] _ in MainActor.assumeIsolated { self?.save() } }
    }
    private func save() {
        guard keepsState else { return }
        saveTimer?.invalidate()
        saveTimer = nil
        if isFileKnown { remembered.keep(settings, over: file) }
        try? own.write(.state, remembered.data())
    }
}
