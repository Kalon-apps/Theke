import AppKit
import BrowserCore
import FileWorker

/// Gives changes of files to the worker, one after the other, and brings its questions and its progress to the window that asked.
@MainActor final class Changes {
    @MainActor final class Job {
        let title: String
        let stop = StopSign()
        weak var window: BrowserController?
        fileprivate(set) var progress: FileWorker.Progress?
        let began = DispatchTime.now()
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
        if on, activity == nil { activity = ProcessInfo.processInfo.beginActivity(options: .userInitiated, reason: "Changing files") }
        if !on { activity.map(ProcessInfo.processInfo.endActivity); activity = nil }
    }

    init(_ app: App) {
        self.app = app
        worker = Worker(journal: app.surroundings.stateFolder + "/changes", trash: app.outside.trash, name: Product.command, mayTouch: app.outside.mayTouch)
        worker.home = app.surroundings.home
    }

    var isBusy: Bool { !jobs.isEmpty }
    func job(of window: BrowserController) -> Job? { jobs.first { $0.window === window } }

    /// Sorts out what a crash has left. Asks nothing of the disk if nothing was ever changed.
    func recover() {
        Work.begin()
        let worker = worker, app = app, job = Job("Looking whether all copies are whole", app.frontWindow)
        jobs.append(job)
        queue.async {
            Worker.manyFiles()
            let all = worker.recover(goOn: { !job.stop.isUp }, tell: { p in DispatchQueue.main.async { MainActor.assumeIsolated { app.changes.tell(job, p) } } })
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
            let isOne = one.damaged.count == 1, what = isOne ? "“\(one.damaged[0])” was not whole. The copy is" : "\(one.damaged.count) copies were not whole. They are"
            window.tell("Interrupted: \(one.title)", what + (one.areInTrash ? " in the Trash; " : " deleted again; ") + (isOne ? "the original is where it was." : "the originals are where they were.")
                + (one.replaced.isEmpty ? "" : " What stood there before, " + one.replaced.map { "“\($0.name)”" }.joined(separator: ", ") + ", is " + (one.replaced.allSatisfy(\.isBack) ? "back in its place." : "in the Trash; you can drag it out in the Finder.")))
        }
        for one in all { if let path = one.waiting, toldWaiting.insert(path).inserted { window.tell("Interrupted: \(one.title)", "The other disk is not connected. Until it is, the original waits in the hidden folder “\(Paths.parent(path) ?? path)”.") } }
        for one in all {
            for rest in one.rests {
                let name = Paths.name(rest.path), folder = Paths.name(Paths.parent(rest.path) ?? "/")
                window.tell("Interrupted: \(one.title)", rest.isDeleted ? "Only a part of “\(name)” could be deleted. The rest is still in “\(folder)”."
                    : "“\(name)” was being taken away from “\(folder)”, so what is there now is not whole. The whole one is the copy" + (rest.copy.map { ": “\($0)”" } ?? " that was made, wherever it is now") + ". Keep that one.")
            }
            if !one.doubtful.isEmpty {
                window.tell("Interrupted: \(one.title)", one.doubtful.map { "“\($0)”" }.joined(separator: ", ") + " may not be whole: something in it is missing or shorter than in the original. It was changed since, so nothing was done with it. Please compare the two.")
            }
        }
        if let last = all.last(where: { $0.damaged.isEmpty && $0.waiting == nil && $0.rests.isEmpty && $0.doubtful.isEmpty }) {
            window.say("Interrupted: \(last.title). " + (last.isNothing ? "Nothing was done" : last.isFinal ? "It is done now" : "What was done is whole"))
        }
    }

    func start(_ change: Change, in window: BrowserController, done: @escaping (Outcome) -> Void) {
        let worker = worker
        run(Worker.title(change), window, { job in
            worker.perform(change, ask: { conflict in Changes.ask(conflict, job) }, goOn: { !job.stop.isUp }, tell: { p in DispatchQueue.main.async { MainActor.assumeIsolated { self.tell(job, p) } } })
        }, done: { $0.map(done) })
    }

    /// `done` gets nil if there was nothing to undo.
    func turn(_ isRedo: Bool, in window: BrowserController, done: @escaping (Outcome?) -> Void) {
        let worker = worker
        run(isRedo ? "Redo" : "Undo", window, { job in
            let tell: (FileWorker.Progress) -> Void = { p in DispatchQueue.main.async { MainActor.assumeIsolated { self.tell(job, p) } } }
            return isRedo ? worker.redo(goOn: { !job.stop.isUp }, tell: tell) : worker.undo(goOn: { !job.stop.isUp }, tell: tell)
        }, done: done)
    }

    private func run(_ title: String, _ window: BrowserController, _ work: @escaping (Job) -> Outcome?, done: @escaping (Outcome?) -> Void) {
        let job = Job(title, window)
        jobs.append(job)
        if jobs.count > 1 { window.showStatus() }
        keepAwake(true)
        Work.begin()
        // The program stays until this is done.
        let app = app
        nonisolated(unsafe) let work = work, done = done
        queue.async {
            let outcome = work(job)
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    _ = app
                    Work.end()
                    self.end(job) { done(outcome) }
                }
            }
        }
    }
    private func end(_ job: Job, _ done: () -> Void = {}) {
        jobs.removeAll { $0 === job }
        done()
        jobs.first?.window?.showStatus()
        guard jobs.isEmpty else { return }
        job.window?.showStatus()
        keepAwake(false)
        whenIdle?()
        whenIdle = nil
    }
    private func tell(_ job: Job, _ progress: FileWorker.Progress) {
        job.progress = progress
        job.window?.showStatus()
    }

    /// Runs on the worker's thread, which waits here for the answer.
    private nonisolated static func ask(_ conflict: Conflict, _ job: Job) -> (Conflict.Answer, forAll: Bool) {
        let gate = DispatchSemaphore(value: 0)
        nonisolated(unsafe) var answer: (Conflict.Answer, forAll: Bool) = (.stop, false)
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                guard let window = job.window, !window.isClosed, !job.stop.isUp else { return _ = gate.signal() }
                // While a question waits nothing is under way, so the Mac may sleep.
                let changes = window.changes
                Work.end()
                changes.keepAwake(false)
                window.ask(conflict) { Work.begin(); changes.keepAwake(true); answer = ($0, $1); gate.signal() }
            }
        }
        gate.wait()
        return answer
    }

    func stop(_ window: BrowserController? = nil) {
        for job in jobs where window == nil || job.window === window { job.stop.raise(); job.window?.dropQuestions(onlyOfChange: true) }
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
