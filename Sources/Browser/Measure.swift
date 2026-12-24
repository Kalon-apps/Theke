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
        Work.settle()
        view.cacheDisplay(in: view.bounds, to: picture)

        /// Two passes of small steps and jumps over the view in front, and the cursor moved with the whole window drawn.
        func times(_ list: RowsView) -> (lines: [String], bytes: Int) {
            let end = list.frame.height - list.scroll.contentView.bounds.height
            guard let rows = list.bitmapImageRepForCachingDisplay(in: list.visibleRect) else { exit(1) }
            func scroll(_ steps: Int, _ y: (Int) -> CGFloat) -> String {
                ms((1...steps).map { step in
                    autoreleasepool {
                        let began = DispatchTime.now()
                        list.scrollTo(y(step))
                        list.cacheDisplay(in: list.visibleRect, to: rows)
                        return seconds(since: began) * 1000
                    }
                })
            }
            var lines: [String] = []
            for pass in ["", ", again"] {
                list.scrollTo(0)
                lines.append("small scroll\(pass) \(scroll(80) { CGFloat($0) * list.rowHeight * 3 }) ms")
                lines.append("far jump\(pass) \(scroll(80) { end * CGFloat($0) / 80 }) ms")
            }
            let keys = (1...80).map { _ in autoreleasepool { () -> Double in
                let began = DispatchTime.now()
                controller.run(.down)
                view.cacheDisplay(in: view.bounds, to: picture)
                return seconds(since: began) * 1000
            } }
            lines.append("cursor down, whole window drawn \(ms(keys)) ms")
            return (lines, rows.bytesPerRow * rows.pixelsHigh)
        }
        func ms(_ x: [Double]) -> String { let x = x.sorted(); return String(format: "%.2f (slowest of 20: %.2f)", x[x.count / 2], x[x.count * 19 / 20]) }
        let list = times(controller.list)
        Work.settle()
        let memory = footprint()
        var groups: [String] = []
        for command in [Command.group_kind, .group_changed, .group_size] {
            let began = DispatchTime.now()
            controller.run(command)
            view.cacheDisplay(in: view.bounds, to: picture)
            groups.append(String(format: "%@ %.0f ms", command.rawValue, seconds(since: began) * 1000))
        }
        times(controller.list).lines.forEach { groups.append("grouped: " + $0) }
        controller.run(.group_none)
        print("items \(controller.pane.model.count)")
        print(String(format: "start to first picture %.0f ms", first))
        list.lines.forEach { print($0) }
        groups.forEach { print($0) }
        print(String(format: "memory %.1f MB, of which the picture %.1f MB", memory, Double(picture.bytesPerRow * picture.pixelsHigh + list.bytes) / 1_048_576))
        // The same with the grid, which is only made now.
        controller.run(.view_grid)
        Work.settle()
        if let grid = controller.grid {
            times(grid).lines.forEach { print("grid: " + $0) }
            print(String(format: "grid: memory %.1f MB", footprint()))
        }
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
