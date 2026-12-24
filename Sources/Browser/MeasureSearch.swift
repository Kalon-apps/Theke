import AppKit
import BrowserCore

/// `--measure-search FOLDER QUERY…`: how long a search takes until its first and its last find, how fast it stops, and what stays in
/// memory; and in the folder itself, how long the list takes after each key of the filter. No window is shown.
@MainActor enum MeasureSearch {
    static func run(_ arguments: [String], _ app: App) {
        guard let i = arguments.firstIndex(of: "--measure-search"), arguments.count > i + 2 else { print("--measure-search FOLDER QUERY…"); exit(2) }
        let folder = Paths.clean(arguments[i + 1])
        print(String(format: "memory before %.0f MB", Measure.footprint()))
        for query in arguments[(i + 2)...] {
            var first: Double?, most = 0.0
            let options = TreeSearch.Options(limit: 100_000), began = DispatchTime.now(), cpu = clock()
            let result = TreeSearch.run(folder, Query(query), options, progress: {
                if first == nil, $0.found.count > 0 { first = seconds(since: began) }
                most = max(most, Measure.footprint())
            })
            let all = seconds(since: began), work = Double(clock() - cpu) / Double(CLOCKS_PER_SEC)
            // Stopped half way: how long until it really ends.
            let warm = DispatchTime.now()
            _ = TreeSearch.run(folder, Query(query), options)
            let half = seconds(since: warm) / 2, stop = StopSign(), again = DispatchTime.now()
            nonisolated(unsafe) var raised = 0.0
            DispatchQueue.global().asyncAfter(deadline: .now() + half) { raised = seconds(since: again); stop.raise() }
            _ = TreeSearch.run(folder, Query(query), options, goOn: { !stop.isUp })
            let late = max(0, seconds(since: again) - raised)
            print("\(query): \(result.found.count) finds in \(result.foldersRead) folders; "
                + String(format: "first %.0f ms, all %.0f ms, repeated %.0f ms, processor %.0f ms, stops after %.1f ms, memory at most %.0f MB", (first ?? all) * 1000, all * 1000, half * 2000, work * 1000, late * 1000, most))
        }
        window(folder, Array(arguments[(i + 2)...]), app)
        exit(0)
    }

    /// The same as the user meets it: from the last key until the finds are drawn.
    private static func window(_ folder: String, _ queries: [String], _ app: App) {
        let controller = app.openWindow([folder], size: NSSize(width: 1000, height: 640)), pane = controller.pane
        func wait(_ isDone: () -> Bool) { while !isDone() { RunLoop.main.run(mode: .default, before: Date(timeIntervalSinceNow: 0.001)) } }
        wait { pane.state != .reading }
        guard let view = controller.window.contentView, let picture = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { exit(1) }
        func draw() { autoreleasepool { view.cacheDisplay(in: view.bounds, to: picture) } }
        draw()
        for query in queries {
            let began = DispatchTime.now()
            pane.find(.search, query)
            wait { (pane.found?.count ?? 0) > 0 || !pane.isSearching }
            draw()
            let first = seconds(since: began)
            wait { !pane.isSearching }
            draw()
            print("in the window, \(query): " + String(format: "first finds drawn after %.0f ms, all after %.0f ms, memory %.0f MB", first * 1000, seconds(since: began) * 1000, Measure.footprint()))
        }
        pane.stopFinding(); draw(); Work.settle()
        print(String(format: "in the window, search closed: memory %.0f MB", Measure.footprint()))
        let times = "report 1".indices.dropFirst().map { end -> Double in
            let began = DispatchTime.now()
            pane.find(.filter, String("report 1"[..<end])); draw()
            return seconds(since: began) * 1000
        }.sorted()
        print("filter in this folder of \(pane.model.listing.count): " + String(format: "a key takes %.1f ms, the slowest %.1f ms", times[times.count / 2], times.last!))
    }
}
