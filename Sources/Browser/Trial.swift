// Only in a build made for it: swift build -c release -Xswiftc -DMEASURING
#if MEASURING
import AppKit
import BrowserCore
import Quartz

/// `--trial FOLDER [PARTS]`: the program uses its own window like a person and writes down every frame. It never takes the keyboard,
/// can't change files, and ends itself. Strokes of a real trackpad can't be made here; try them by hand. scripts/measure-window.sh makes the folders and starts it.
@MainActor final class Trial: NSObject {
    private let app: App, root: String
    private var window: BrowserController!
    private var link: CADisplayLink?
    private var stamps: [Double] = [], busy: [Double] = [], draws: [(ms: Double, points: Double)] = []
    private var busyNow = 0.0, awake = DispatchTime.now(), step: (() -> Void)?, wasHidden = false

    static func run(_ arguments: [String], _ app: App) {
        guard let i = arguments.firstIndex(of: "--trial"), arguments.count > i + 1 else { print("--trial FOLDER [PARTS]"); exit(2) }
        // Whatever happens, the window goes away.
        DispatchQueue.global().asyncAfter(deadline: .now() + 100) { print("the trial took too long"); exit(3) }
        setlinebuf(stdout)
        let trial = Trial(app, arguments[i + 1])
        // Without the usual start: it would open a window of its own and come to the front, away from what the person is typing in.
        NSApp.delegate = nil
        NSApp.setActivationPolicy(.accessory)
        let only = Set(arguments[(i + 2)...])
        DispatchQueue.main.async { Task { @MainActor in await trial.all(only); exit(0) } }
        let activity = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .latencyCritical], reason: "measuring")
        withExtendedLifetime((trial, activity)) { NSApp.run() }
    }
    private init(_ app: App, _ root: String) { (self.app, self.root) = (app, root) }

    private func say(_ text: String) { print(text) }

    // MARK: Watching

    private func watch() {
        let observer = CFRunLoopObserverCreateWithHandler(nil, CFRunLoopActivity.beforeWaiting.rawValue | CFRunLoopActivity.afterWaiting.rawValue, true, .max) { [weak self] _, what in
            MainActor.assumeIsolated {
                guard let self else { return }
                if what == .afterWaiting { self.awake = .now() } else { self.busyNow += seconds(since: self.awake) * 1000; self.awake = .now() }
            }
        }
        CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
        // How long drawing the rows takes, without a change in the view itself.
        let method = class_getInstanceMethod(RowsView.self, #selector(NSView.draw(_:)))!
        typealias Draw = @convention(c) (NSView, Selector, NSRect) -> Void
        let before = unsafeBitCast(method_getImplementation(method), to: Draw.self)
        let block: @convention(block) (NSView, NSRect) -> Void = { [weak self] view, rect in
            MainActor.assumeIsolated {
                let began = DispatchTime.now()
                before(view, #selector(NSView.draw(_:)), rect)
                self?.draws.append((seconds(since: began) * 1000, rect.height))
            }
        }
        method_setImplementation(method, imp_implementationWithBlock(block))
        link = window.window.contentView!.displayLink(target: self, selector: #selector(frame))
        link?.add(to: .main, forMode: .common)
    }
    @objc private func frame(_ link: CADisplayLink) {
        stamps.append(link.timestamp)
        busy.append(busyNow + seconds(since: awake) * 1000)
        (busyNow, awake) = (0, .now())
        if !window.window.occlusionState.contains(.visible) { wasHidden = true }
        step?()
    }
    private func pause(_ s: Double) async { try? await Task.sleep(for: .seconds(s)) }
    private func settled(_ limit: Double = 10) async {
        let end = Date(timeIntervalSinceNow: limit)
        var calm = 0
        while Date() < end, calm < 3 { await pause(0.02); calm = Work.open == 0 ? calm + 1 : 0 }
    }

    /// Runs `each` once a frame for some seconds, or until it says that it is over.
    private func frames(_ name: String, _ length: Double, _ each: @escaping (Int) -> Bool) async {
        await settled(3)
        (stamps, busy, draws, busyNow, wasHidden) = ([], [], [], 0, false)
        var n = 0, isOver = false
        let end = Date(timeIntervalSinceNow: length)
        step = { [weak self] in guard !isOver else { return }; n += 1; if Date() > end || !each(n) { isOver = true; self?.step = nil } }
        while !isOver { await pause(0.02) }
        let due = 1 / Double(window.window.screen?.maximumFramesPerSecond ?? 60)
        guard stamps.count > 3 else { return say("\(name): no frames") }
        let gaps = zip(stamps.dropFirst(), stamps).map { $0 - $1 }, expected = Int(((stamps.last! - stamps[0]) / due).rounded()), shown = gaps.count
        let late = max(0, expected - shown), work = busy.dropFirst().sorted(), drawn = draws.map(\.ms).sorted()
        func at(_ x: [Double], _ part: Double) -> Double { x.isEmpty ? 0 : x[min(x.count - 1, Int(Double(x.count) * part))] }
        say(String(format: "%@: frames %d of %d, late %.1f %%, longest %.1f ms, main thread per frame middle %.2f, 95 %% %.2f, most %.2f ms, over 8.3 ms %.1f %%, drawing the rows %d times, middle %.2f, most %.2f ms, %.0f points high%@",
                   name, shown, expected, 100 * Double(late) / Double(max(1, expected)), gaps.max()! * 1000, at(work, 0.5), at(work, 0.95), work.last ?? 0,
                   100 * Double(work.filter { $0 > 8.33 }.count) / Double(max(1, work.count)), draws.count, at(drawn, 0.5), drawn.last ?? 0, draws.map(\.points).max() ?? 0, wasHidden ? "  NOT VISIBLE, DOES NOT COUNT" : ""))
    }
    private func time(_ name: String, _ work: () -> Void, until: @escaping () -> Bool) async {
        await settled(3)
        let began = DispatchTime.now()
        work()
        while !until(), seconds(since: began) < 10 { try? await Task.sleep(for: .microseconds(300)) }
        // The next frame shows it.
        let count = stamps.count
        while stamps.count < count + 1 { try? await Task.sleep(for: .microseconds(300)) }
        let shown = seconds(since: began) * 1000
        await settled()
        say(String(format: "%@: shown after %.1f ms, all quiet after %.1f ms", name, shown, seconds(since: began) * 1000 - 60))
    }

    // MARK: Acting

    /// What a finger does: fast, then slower and slower.
    private func wheel(_ view: NSScrollView, _ dy: Double) {
        guard let e = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: Int32(-dy), wheel2: 0, wheel3: 0) else { return }
        e.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
        if let event = NSEvent(cgEvent: e) { view.scrollWheel(with: event) }
    }
    private func scroll(_ name: String, _ view: NSScrollView, _ length: Double, up: Bool = false, speed: Double) async {
        await frames(name, length) { n in
            // One stroke a half second long, again and again.
            let part = Double(n % 60) / 60
            self.wheel(view, (up ? -1 : 1) * max(1, speed * pow(1 - part, 1.6)))
            let clip = view.contentView.bounds, end = view.documentView!.frame.height - clip.height
            return up ? clip.minY > 0 : clip.minY < end - 1
        }
    }
    private func key(_ code: UInt16, _ text: String, _ flags: NSEvent.ModifierFlags = []) {
        guard let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.window.windowNumber, context: nil,
                                       characters: text, charactersIgnoringModifiers: text, isARepeat: false, keyCode: code) else { return }
        window.window.sendEvent(e)
    }
    private static let down = String(UnicodeScalar(NSDownArrowFunctionKey)!)

    private func go(_ folder: String) async {
        let path = root + "/" + folder
        await time("into \(folder)", { window.go(path) }, until: { [self] in window.pane.folder == path && window.pane.state == .ready })
    }

    private func all(_ only: Set<String>) async {
        func wants(_ part: String) -> Bool { only.isEmpty || only.contains(part) }
        let screen = NSScreen.main!.visibleFrame
        window = app.openWindow([root + "/100"], size: NSSize(width: 1200, height: 800))
        window.window.setFrame(NSRect(x: screen.midX - 368, y: screen.maxY - 936, width: 737, height: 936), display: false)
        // A window manager would tile it and move the windows of the person. It leaves dialogs where they are.
        window.window.setAccessibilitySubrole(.dialog)
        window.window.level = .floating
        window.window.orderFrontRegardless()
        while window.pane.state == .reading { try? await Task.sleep(for: .microseconds(300)) }
        window.window.displayIfNeeded()
        CATransaction.flush()
        let first = Trial.sinceStart()
        watch()
        await settled()
        await pause(0.7)
        say(String(format: "start: first picture %.0f ms after the start of the process", first))
        let frame = window.window.frame
        say("window \(Int(frame.width)) x \(Int(frame.height)), screen \(window.window.screen?.maximumFramesPerSecond ?? 0) Hz, visible \(window.window.occlusionState.contains(.visible)), in front \(NSApp.isActive), windows \(app.windows.count), files \(window.list.scroll.frame.size), dark \(window.look.palette.isDark)")
        let atRest = Trial.footprint()
        say(String(format: "memory at rest %.1f MB", atRest))

        if wants("folders") {
            for folder in ["10000", "100", "100000", "100", "10000"] { await go(folder) }
            await time("out to the folder above", { window.run(.parent_folder) }, until: { [self] in window.pane.folder == root && window.pane.state == .ready })
        }
        if wants("list") || wants("icons") {
            for (name, folder, speed) in only.contains("icons") ? [("programs never seen before", "programs", 45.0)] : [("10,000 names", "10000", 45.0), ("programs never seen before", "programs", 45), ("300 kinds of files", "kinds", 45), ("10,000 names, fast", "10000", 220)] {
                window.go(root + "/" + folder)
                await settled()
                window.list.scrollTo(0)
                await pause(0.4)
                await scroll("list, \(name), first time", window.list.scroll, 2.5, speed: speed)
                await scroll("list, \(name), back", window.list.scroll, 2.5, up: true, speed: speed)
            }
        }
        if wants("rest") { await pause(6); say(String(format: "memory after 6 quiet seconds %.1f MB", Trial.footprint())) }
        if wants("keys") {
            window.go(root + "/preview")
            await settled()
            // macOS repeats a held key every 30 ms at the fastest setting.
            await frames("arrow held, with previews", 2.5) { n in if n % 4 == 0 { self.key(125, Trial.down, [.function, .numericPad]) }; return true }
            window.go(root + "/10000")
            await settled()
            await frames("arrow held, 10,000 names", 2.5) { n in if n % 4 == 0 { self.key(125, Trial.down, [.function, .numericPad]) }; return true }
        }
        if wants("typing") {
            window.go(root + "/10000")
            await settled()
            window.run(.filter)
            let letters = Array("data 10")
            // Seven keys, about eight in a second.
            await frames("typing a name, 10,000 names", 1.5) { n in if n % 15 == 0, n / 15 <= letters.count { self.key(200, String(letters[n / 15 - 1])) }; return true }
            say("    \(window.pane.shown.count) names are left")
            say("    busy frames: " + busy.enumerated().filter { $0.element > 4 }.map { String(format: "%d: %.1f ms", $0.offset, $0.element) }.joined(separator: ", "))
            window.run(.clear); window.run(.clear)
        }
        if wants("over") {
            await frames("the list of commands comes and goes", 2) { n in
                if n % 40 == 1 { self.window.run(.command_palette); self.window.palette.map { Motion.appear($0, self.window.look, isSeen: true) } }
                if n == 3 { let layer = self.window.palette?.layer; self.say("it fades in: \(layer?.animation(forKey: "appear") != nil), so far \(layer?.presentation()?.opacity ?? -1), macOS wants no motion: \(NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)") }
                if n % 40 == 30 { self.window.closeOverlays() }
                return true
            }
            window.closeOverlays()
            for wait in [0.5, 2, 5, 10] { await pause(wait); say(String(format: "memory %.1f s later %.1f MB", wait, Trial.footprint())) }
        }
        if wants("columns") {
            await time("to columns", { window.run(.view_columns) }, until: { true })
            if let rows = window.active?.scroll { await scroll("columns, 10,000 names", rows, 1.5, speed: 45) }
            await time("to the list", { window.run(.view_list) }, until: { true })
        }
        if wants("resize") {
            let begun = window.window.frame
            await frames("resizing", 2) { n in
                var f = begun
                f.size.width -= 200 * abs(sin(Double(n) / 25)); f.size.height -= 120 * abs(sin(Double(n) / 25))
                self.window.window.setFrame(f, display: true)
                return true
            }
            window.window.setFrame(begun, display: true)
        }
        if wants("grid") {
            for (name, folder) in [("pictures never seen before", "photos"), ("10,000 names", "10000")] {
                window.go(root + "/" + folder)
                await settled()
                await time("to the grid, \(name)", { window.run(.view_grid) }, until: { true })
                await pause(0.5)
                if let rows = window.active?.scroll {
                    await scroll("grid, \(name), first time", rows, 2.5, speed: 45)
                    await scroll("grid, \(name), back", rows, 2.5, up: true, speed: 45)
                }
                say(String(format: "    memory %.1f MB", Trial.footprint()))
                await time("to columns", { window.run(.view_columns) }, until: { true })
                await time("to the list", { window.run(.view_list) }, until: { true })
            }
        }
        if wants("idle") {
            window.go(root + "/100")
            await settled()
            await pause(2)
            link?.isPaused = true
            let before = Trial.processor()
            await pause(10)
            say(String(format: "at rest for 10 seconds: %.1f ms of the processor", (Trial.processor() - before) * 1000))
            link?.isPaused = false
        }
        if wants("ten") {
            // Each folder once in the one tab, so that what the program keeps for all of them is there already.
            let folders = ["100", "1000", "10000", "preview", "kinds", "100", "1000", "10000", "preview"]
            for folder in folders { window.go(root + "/" + folder); await settled(); await pause(0.2) }
            say(String(format: "memory with one tab %.1f MB", Trial.footprint()))
            await pause(6)
            say(String(format: "memory with one tab after 6 quiet seconds %.1f MB", Trial.footprint()))
            for folder in folders { window.run(.new_tab); window.go(root + "/" + folder); await settled(); await pause(0.2) }
            say(String(format: "memory with %d tabs %.1f MB", window.panes.count, Trial.footprint()))
            await pause(6)
            say(String(format: "memory with %d tabs after 6 quiet seconds %.1f MB", window.panes.count, Trial.footprint()))
            await frames("from tab to tab", 2) { n in if n % 20 == 0 { self.window.run(.next_tab) }; return true }
            while window.panes.count > 1 { window.run(.close_tab) }
            await pause(2)
            say(String(format: "memory after closing nine %.1f MB", Trial.footprint()))
        }
        if only.contains("look") {
            // Only the window with the keyboard can have Quick Look, so here alone the program comes to the front.
            NSApp.activate(ignoringOtherApps: true)
            window.window.makeKeyAndOrderFront(nil)
            window.go(root + "/preview")
            await settled()
            window.quickLook.toggle(window.pane.chosenPaths)
            await pause(1.5)
            say("Quick Look is open: \(QLPreviewPanel.sharedPreviewPanelExists() && QLPreviewPanel.shared().isVisible), item \(QLPreviewPanel.sharedPreviewPanelExists() ? QLPreviewPanel.shared().currentPreviewItem?.previewItemURL?.lastPathComponent ?? "none" : "none")")
            key(125, Trial.down, [.function, .numericPad])
            await pause(0.7)
            say("    after one row down: \(QLPreviewPanel.sharedPreviewPanelExists() ? QLPreviewPanel.shared().currentPreviewItem?.previewItemURL?.lastPathComponent ?? "none" : "none"), the cursor is on \(window.pane.cursorPath.map(Paths.name) ?? "none")")
            window.quickLook.toggle(window.pane.chosenPaths)
            await pause(0.7)
            say("Quick Look is closed: \(!QLPreviewPanel.sharedPreviewPanelExists() || !QLPreviewPanel.shared().isVisible)")
            NSApp.setActivationPolicy(.regular)
            window.window.level = .normal
            window.window.setAccessibilitySubrole(.standardWindow)
            await pause(1)
            let usual = window.window.frame.size
            window.window.toggleFullScreen(nil)
            for _ in 0..<60 where window.window.frame.size == usual || !window.window.styleMask.contains(.fullScreen) { await pause(0.1) }
            await pause(1.5)
            say("full screen: \(window.window.styleMask.contains(.fullScreen)), window \(window.window.frame.size) of \(window.window.screen?.frame.size ?? .zero), files \(window.list.scroll.frame)")
            await scroll("list in full screen", window.list.scroll, 1.5, speed: 45)
            window.window.toggleFullScreen(nil)
            for _ in 0..<60 where window.window.frame.size != usual { await pause(0.1) }
            await pause(0.5)
            say("back from it: \(!window.window.styleMask.contains(.fullScreen)), window \(window.window.frame.size)")
        }
        if wants("tabs") {
            let before = Trial.footprint()
            await time("new tab", { window.run(.new_tab) }, until: { [self] in window.pane.state == .ready })
            await time("other tab", { window.run(.next_tab) }, until: { [self] in window.pane.state == .ready })
            await time("close tab", { window.run(.close_tab) }, until: { true })
            let first = window!
            var second: BrowserController!
            await time("new window", { second = app.openWindow([root + "/10000"]); second.window.setAccessibilitySubrole(.dialog); second.window.level = .floating; second.window.orderFrontRegardless() }, until: { second.pane.state == .ready })
            let open = Trial.footprint()
            await time("close window", { second.window.performClose(nil); second = nil }, until: { [self] in app.windows.count == 1 })
            window = first
            await pause(1)
            say(String(format: "memory before %.1f MB, with a second window %.1f MB, after closing it %.1f MB; windows left %d", before, open, Trial.footprint(), app.windows.count))
        }
        window.go(root + "/100")
        await settled()
        await pause(1.5)
        say(String(format: "memory at the end %.1f MB, at the start %.1f MB; still under way %d", Trial.footprint(), atRest, Work.open))
        window.window.orderOut(nil)
    }

    private static func sinceStart() -> Double {
        var info = proc_bsdinfo()
        proc_pidinfo(getpid(), PROC_PIDTBSDINFO, 0, &info, Int32(MemoryLayout<proc_bsdinfo>.size))
        return (Date().timeIntervalSince1970 - Double(info.pbi_start_tvsec) - Double(info.pbi_start_tvusec) / 1e6) * 1000
    }
    private static func processor() -> Double {
        var u = rusage()
        getrusage(RUSAGE_SELF, &u)
        return Double(u.ru_utime.tv_sec + u.ru_stime.tv_sec) + Double(u.ru_utime.tv_usec + u.ru_stime.tv_usec) / 1e6
    }
    private static func footprint() -> Double {
        var info = task_vm_info_data_t(), count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / 4)
        _ = withUnsafeMutablePointer(to: &info) { $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) } }
        return Double(info.phys_footprint) / 1_048_576
    }
}
#endif
