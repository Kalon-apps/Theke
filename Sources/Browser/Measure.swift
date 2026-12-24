import AppKit
import BrowserCore

/// `--measure FOLDER`: how long from the start of the program to the first complete picture of the folder, how long a scroll takes
/// to draw, and how much memory is used. No window is shown.
@MainActor enum Measure {
    static func run(_ arguments: [String], _ app: App) {
        guard let i = arguments.firstIndex(of: "--measure"), arguments.count > i + 1 else { print("--measure FOLDER"); exit(2) }
        let controller = app.openWindow([Paths.clean(arguments[i + 1])], size: NSSize(width: 1000, height: 640))
        while controller.pane.state == .reading { RunLoop.main.run(mode: .default, before: Date(timeIntervalSinceNow: 0.001)) }
        guard let view = controller.window.contentView, let picture = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { exit(1) }
        view.cacheDisplay(in: view.bounds, to: picture)
        let first = sinceStart()
        Snapshot.settle()
        view.cacheDisplay(in: view.bounds, to: picture)

        let list = controller.list, end = list.frame.height - list.scroll.contentView.bounds.height
        guard let rows = list.bitmapImageRepForCachingDisplay(in: list.visibleRect) else { exit(1) }
        func scroll(_ steps: Int, _ y: (Int) -> CGFloat) -> [Double] {
            (1...steps).map { step in
                autoreleasepool {
                    let began = DispatchTime.now()
                    list.scrollTo(y(step))
                    list.cacheDisplay(in: list.visibleRect, to: rows)
                    return seconds(since: began) * 1000
                }
            }.sorted()
        }
        let small = scroll(80) { CGFloat($0) * list.rowHeight * 3 }, far = scroll(80) { end * CGFloat($0) / 80 }
        let keys = (1...80).map { _ in autoreleasepool { () -> Double in
            let began = DispatchTime.now()
            controller.run(.down)
            view.cacheDisplay(in: view.bounds, to: picture)
            return seconds(since: began) * 1000
        } }.sorted()
        Snapshot.settle()
        func ms(_ x: [Double]) -> String { String(format: "%.2f (slowest of 20: %.2f)", x[x.count / 2], x[x.count * 19 / 20]) }
        print("items \(controller.pane.model.count)")
        print(String(format: "start to first picture %.0f ms", first))
        print("small scroll \(ms(small)) ms")
        print("far jump \(ms(far)) ms")
        print("cursor down, whole window drawn \(ms(keys)) ms")
        print(String(format: "memory %.1f MB, of which the picture %.1f MB", footprint(), Double(picture.bytesPerRow * picture.pixelsHigh + rows.bytesPerRow * rows.pixelsHigh) / 1_048_576))
        exit(0)
    }

    private static func sinceStart() -> Double {
        var info = proc_bsdinfo()
        proc_pidinfo(getpid(), PROC_PIDTBSDINFO, 0, &info, Int32(MemoryLayout<proc_bsdinfo>.size))
        return (Date().timeIntervalSince1970 - Double(info.pbi_start_tvsec) - Double(info.pbi_start_tvusec) / 1e6) * 1000
    }
    private static func footprint() -> Double {
        var info = task_vm_info_data_t(), count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / 4)
        _ = withUnsafeMutablePointer(to: &info) { $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) } }
        return Double(info.phys_footprint) / 1_048_576
    }
}
