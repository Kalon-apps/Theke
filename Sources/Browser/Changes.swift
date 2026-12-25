import AppKit
import BrowserCore
import FileWorker

/// What holds a job back, and whether it has begun. Asked from both threads.
private final class Gate: @unchecked Sendable {
    private let lock = NSCondition()
    private var held = false, begun = false, dropped = false
    var isPaused: Bool { lock.withLock { held } }
    func hold(_ on: Bool) {
        lock.withLock {
            held = on
            lock.broadcast()
        }
    }
    func pass() {
        lock.withLock { while held { lock.wait() } }
    }
    /// False if it was dropped while it waited.
    func begin() -> Bool {
        lock.withLock {
            begun = !dropped
            return begun
        }
    }
    /// True if it had not begun, and now never will.
    func drop() -> Bool {
        lock.withLock {
            dropped = !begun
            return dropped
        }
    }
}

/// Gives changes of files to the worker, one after the other, and brings its questions and its progress to the window that asked.
@MainActor final class Changes {
    @MainActor final class Job {
        let title: String
        let stop = StopSign()
        weak var window: BrowserController?
        fileprivate(set) var progress: FileWorker.Progress?
        let began = DispatchTime.now()
        fileprivate let gate = Gate()
        var isPaused: Bool { gate.isPaused }
        fileprivate var pace = Pace()
        /// A question of its own is on the screen.
        fileprivate var isAsking = false
        /// Ends a job that has not begun.
        fileprivate var end: () -> Void = {}
        /// Asked on the worker's thread between two pieces of work; it is held there during a pause.
        fileprivate nonisolated func goOn() -> Bool {
            gate.pass()
            return !stop.isUp
        }
        init(_ title: String, _ window: BrowserController?) { (self.title, self.window) = (title, window) }
    }

    private unowned let app: App
    let worker: Worker
    private let queue = DispatchQueue(label: "files.change", qos: .userInitiated)
    /// What is being pasted from a cut, until it is there.
    var arriving: [String]?
    /// What is on its way to the Trash.
    var leaving: [String]?
    /// The first one is being done.
    private(set) var jobs: [Job] = []
    /// What was cut, and the state of the clipboard at that time. Pasting moves it.
    private(set) var cut: (paths: Set<String>, clipboard: Int)?
    private var whenIdle: (() -> Void)?
    /// While something is being done the Mac doesn't go to sleep by itself, and macOS doesn't slow the program down.
    private var activity: NSObjectProtocol?
    var keepsAwake: Bool { activity != nil }
    private func keepAwake(_ on: Bool) {
        if on, activity == nil { activity = ProcessInfo.processInfo.beginActivity(options: .userInitiated, reason: "File operation") }
        if !on { activity.map(ProcessInfo.processInfo.endActivity); activity = nil }
    }

    init(_ app: App) {
        self.app = app
        worker = Worker(journal: app.surroundings.stateFolder + "/changes", trash: app.outside.trash, name: Product.command, mayTouch: app.outside.mayTouch)
        worker.home = app.surroundings.home
        worker.administrator = app.outside.administrator
    }

    var isBusy: Bool { !jobs.isEmpty }
    func job(of window: BrowserController) -> Job? { jobs.first { $0.window === window } }

    /// Sorts out what a crash has left. Asks nothing of the disk if nothing was ever changed.
    func recover() {
        Work.begin()
        let worker = worker, app = app, job = Job("Checking recent copies", app.frontWindow)
        jobs.append(job)
        // Never one that waits.
        _ = job.gate.begin()
        queue.async {
            Worker.manyFiles()
            let all = worker.recover(goOn: { job.goOn() }, tell: { p in DispatchQueue.main.async { MainActor.assumeIsolated { app.changes.tell(job, p) } } })
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    Work.end()
                    app.changes.end(job)
                    app.changes.tell(all)
                }
            }
        }
    }
    /// Said once, not again with every disk that comes or goes.
    private var toldWaiting: Set<String> = []
    /// What was found in the notes of changes that never came to their end.
    func tell(_ all: [Worker.Interrupted]) {
        guard let window = app.frontWindow else { return }
        for one in all where !one.damaged.isEmpty {
            let isOne = one.damaged.count == 1, what = isOne ? "“\(one.damaged[0])” was incomplete. It was " : "\(one.damaged.count) copies were incomplete. They were "
            window.tell("Interrupted: \(one.title)", what + (one.areInTrash ? "moved to the Trash; " : "deleted; ") + (isOne ? "the original is unchanged." : "the originals are unchanged.")
                + (one.replaced.isEmpty ? "" : " The previous " + one.replaced.map { "“\($0.name)”" }.joined(separator: ", ") + ", is " + (one.replaced.allSatisfy(\.isBack) ? "back in its place." : "in the Trash; you can drag it out in Finder.")))
        }
        for one in all { if let path = one.waiting, toldWaiting.insert(path).inserted { window.tell("Interrupted: \(one.title)", "The other disk is not connected. Until it is, the original is kept in the hidden folder “\(Paths.parent(path) ?? path)”.") } }
        for one in all {
            for rest in one.rests {
                let name = Paths.name(rest.path), folder = Paths.name(Paths.parent(rest.path) ?? "/")
                window.tell("Interrupted: \(one.title)", rest.isDeleted ? "“\(name)” was only partly deleted. The rest is still in “\(folder)”."
                    : "“\(name)” was being taken away from “\(folder)”, so what is there now is incomplete. The complete one is the copy" + (rest.copy.map { ": “\($0)”" } ?? " that was made, wherever it is now") + ". Keep that one.")
            }
            func names(_ all: [String]) -> String { all.map { "“\($0)”" }.joined(separator: ", ") }
            if !one.beside.isEmpty { window.tell("Interrupted: \(one.title)", "The item to be replaced is still there, now named \(names(one.beside)). Please check which one to keep.") }
            if !one.changed.isEmpty { window.tell("Interrupted: \(one.title)", "\(names(one.changed)) has changed since, so it was not undone.") }
            if !one.doubtful.isEmpty {
                window.tell("Interrupted: \(one.title)", one.doubtful.map { "“\($0)”" }.joined(separator: ", ") + " may be incomplete: something is missing or shorter than in the original. It has changed since, so it was left alone. Please compare the two.")
            }
        }
        if let last = all.last(where: { $0.damaged.isEmpty && $0.waiting == nil && $0.rests.isEmpty && $0.doubtful.isEmpty && $0.beside.isEmpty && $0.changed.isEmpty }) {
            window.say("Interrupted: \(last.title). " + (last.isNothing ? "Nothing was changed" : last.isFinal ? "It is complete now" : "What was finished is complete"))
        }
    }

    func start(_ change: Change, agreed: Held = Held(), confirmed: [String: Worker.Identity] = [:], in window: BrowserController, done: @escaping (Outcome) -> Void) {
        let worker = worker
        run(Worker.title(change), window, { job in
            worker.perform(change, ask: { conflict in Changes.ask(job, unanswered: (.stop, false)) { window, answer in window.ask(conflict) { answer(($0, $1)) } } },
                           loosen: { held in agreed.covers(held) || Changes.ask(job, unanswered: false) { window, answer in window.ask(held, for: change, answer: answer) } }, confirmed: confirmed, goOn: { job.goOn() }, tell: { p in DispatchQueue.main.async { MainActor.assumeIsolated { self.tell(job, p) } } })
        }, done: { $0.map(done) })
    }

    /// `done` gets nil if there was nothing to undo.
    func turn(_ isRedo: Bool, in window: BrowserController, done: @escaping (Outcome?) -> Void) {
        let worker = worker
        run(isRedo ? "Redo" : "Undo", window, { job in
            let tell: (FileWorker.Progress) -> Void = { p in DispatchQueue.main.async { MainActor.assumeIsolated { self.tell(job, p) } } }
            return isRedo ? worker.redo(goOn: { job.goOn() }, tell: tell) : worker.undo(goOn: { job.goOn() }, tell: tell)
        }, done: done)
    }

    private func run(_ title: String, _ window: BrowserController, _ work: @escaping (Job) -> Outcome?, done: @escaping (Outcome?) -> Void) {
        let job = Job(title, window)
        jobs.append(job)
        if jobs.count > 1 { app.windows.forEach { $0.showStatus() } }
        keepAwake(true)
        Work.begin()
        // The program stays until this is done.
        let app = app
        job.end = { [unowned self, unowned job] in
            Work.end()
            end(job) { done(.stopped(job.title)) }
        }
        nonisolated(unsafe) let work = work, done = done
        queue.async {
            // Stopped while it waited, and ended already.
            guard job.gate.begin() else { return }
            let outcome = work(job)
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    _ = app
                    // The last piece may have ended before the pause was noticed.
                    self.goOn(job)
                    Work.end()
                    self.end(job) { done(outcome) }
                }
            }
        }
    }
    private func end(_ job: Job, _ done: () -> Void = {}) {
        jobs.removeAll { $0 === job }
        done()
        app.windows.forEach { $0.showStatus() }
        guard jobs.isEmpty else { return }
        job.window?.showStatus()
        keepAwake(false)
        whenIdle?()
        whenIdle = nil
    }
    func tell(_ job: Job, _ progress: FileWorker.Progress) {
        job.progress = progress
        if !job.isPaused { job.pace.add(progress.done, at: Double(DispatchTime.now().uptimeNanoseconds) / 1e9) }
        job.window?.showStatus()
    }
    /// "12 MB/s  ·  about 3 min left", for a copy that has been under way for a while.
    func pace(of job: Job) -> String? {
        guard !job.isPaused, let progress = job.progress, progress.total > 1 << 20,
              let now = job.pace.estimate(total: progress.total, after: app.outside.paceAfter) else { return nil }
        return "\(app.settings.wording.size(now.speed))/s  ·  \(Pace.left(now.left))"
    }

    /// Holds the job that is being done, or lets it go on. What is held is not under way, and doesn't keep the Mac awake.
    func togglePause() {
        guard let job = jobs.first, !job.isAsking else { return }
        job.pace.reset()
        if job.isPaused { goOn(job) } else {
            job.gate.hold(true)
            Work.end()
            keepAwake(false)
        }
        app.windows.forEach { $0.showStatus() }
    }
    private func goOn(_ job: Job) {
        guard job.isPaused else { return }
        Work.begin()
        keepAwake(true)
        job.gate.hold(false)
    }

    /// Runs on the worker's thread, which waits here for the answer.
    private nonisolated static func ask<Answer>(_ job: Job, unanswered: Answer, _ show: @escaping @MainActor (BrowserController, @escaping (Answer) -> Void) -> Void) -> Answer {
        let gate = DispatchSemaphore(value: 0)
        nonisolated(unsafe) var answer = unanswered
        nonisolated(unsafe) let show = show
        // No question while it is paused.
        job.gate.pass()
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                guard let window = job.window, !window.isClosed, !job.stop.isUp else { return _ = gate.signal() }
                // While a question waits nothing is under way, so the Mac may sleep.
                let changes = window.changes
                // Paused in the last moment: the question shows all the same.
                changes.goOn(job)
                job.isAsking = true
                Work.end()
                changes.keepAwake(false)
                show(window) { job.isAsking = false; Work.begin(); changes.keepAwake(true); answer = $0; gate.signal() }
            }
        }
        gate.wait()
        return answer
    }

    func stop(_ window: BrowserController? = nil) {
        // Those that wait first, so that none of them begins when the first one ends.
        for job in jobs.reversed() where window == nil || job.window === window { stop(job) }
    }
    func stop(_ job: Job) {
        guard jobs.contains(where: { $0 === job }) else { return }
        job.stop.raise()
        job.window?.dropQuestions(onlyOfChange: true)
        if job.gate.drop() { return job.end() }
        goOn(job)
    }
    /// Stops everything; `then` runs when the item at hand is whole.
    func stopAll(then: @escaping () -> Void) {
        guard isBusy else { return then() }
        whenIdle = then
        stop()
    }

    // MARK: Cut

    func setCut(_ paths: [String]?) {
        cut = paths.map { (Set($0), app.outside.clipboardState) }
        app.windows.forEach { $0.redrawRows() }
    }
    /// Whether these files on the clipboard are the ones that were cut.
    func isCut(_ paths: [String]) -> Bool { cut.map { $0.clipboard == app.outside.clipboardState && $0.paths == Set(paths) } ?? false }
}
