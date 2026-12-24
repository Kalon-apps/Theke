import BrowserCore
import Foundation

/// Adds up what is in folders, away from the main thread.
enum FolderSizes {
    /// `tell` gets what is known of each path a few times a second, and at the end, unless it was stopped.
    @MainActor static func measure(_ paths: [String], mayLook: @escaping @Sendable (String) -> Bool, _ stop: StopSign, tell: @escaping @MainActor ([String: TreeSize], _ isLast: Bool) -> Void) {
        Work.begin()
        DispatchQueue.global(qos: .userInitiated).async {
            var known: [String: TreeSize] = [:], told = DispatchTime.now()
            for path in paths {
                guard !stop.isUp else { break }
                known[path] = TreeSize.of(path, mayLook: mayLook, goOn: { !stop.isUp }) { soFar in
                    guard seconds(since: told) > 0.15 else { return }
                    told = .now()
                    let now = known.merging([path: soFar]) { $1 }
                    DispatchQueue.main.async { if !stop.isUp { tell(now, false) } }
                }
            }
            let all = known
            DispatchQueue.main.async {
                Work.end()
                if !stop.isUp { tell(all, true) }
            }
        }
    }
}
