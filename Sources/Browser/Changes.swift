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
    /// The first one is being done.
    private(set) var jobs: [Job] = []
    /// What was cut, and the state of the clipboard at that time. Pasting moves it.
    private(set) var cut: (paths: Set<String>, clipboard: Int)?
    private var whenIdle: (() -> Void)?
    /// While something is being done the Mac doesn't go to sleep by itself, and macOS doesn't slow the program down.
    private var activity: NSObjectProtocol?

    init(_ app: App) {
        self.app = app
        worker = Worker(journal: app.surroundings.stateFolder + "/changes", trash: app.outside.trash, name: Product.command, mayTouch: app.outside.mayTouch)
    }

    var isBusy: Bool { !jobs.isEmpty }
    func job(of window: BrowserController) -> Job? { jobs.first { $0.window === window } }

    /// Sorts out what a crash has left. Asks nothing of the disk if nothing was ever changed.
    func recover() {
        Work.begin()
        let worker = worker, app = app
        queue.async {
            Worker.manyFiles()
            let all = worker.recover()
            DispatchQueue.main.async {
                Work.end()
                app.changes.tell(all)
            }
        }
    }
    /// What was found in the notes of changes that never came to their end.
    func tell(_ all: [Worker.Interrupted]) {
        guard let window = app.frontWindow else { return }
        for one in all where !one.damaged.isEmpty {
            let what = one.damaged.count == 1 ? "“\(one.damaged[0])” was not whole. The copy is in the Trash; the original is where it was." : "\(one.damaged.count) copies were not whole. They are in the Trash; the originals are where they were."
            window.tell("“\(one.title)” was interrupted", what)
        }
        if let last = all.last(where: \.damaged.isEmpty) { window.say("“\(last.title)” was interrupted. What was done is whole and can be undone") }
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
        if activity == nil { activity = ProcessInfo.processInfo.beginActivity(options: .userInitiated, reason: "Changing files") }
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
                    self.jobs.removeAll { $0 === job }
                    done(outcome)
                    if self.jobs.isEmpty {
                        self.activity.map(ProcessInfo.processInfo.endActivity)
                        self.activity = nil
                        self.whenIdle?()
                        self.whenIdle = nil
                    }
                }
            }
        }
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
                // While a question waits nothing is under way.
                Work.end()
                window.ask(conflict) { Work.begin(); answer = ($0, $1); gate.signal() }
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
