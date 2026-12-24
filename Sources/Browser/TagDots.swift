import BrowserCore
import Foundation

/// The colours of the tags of what one view draws. They are read when a row is first drawn, away from the main thread.
@MainActor final class TagDots {
    var folder = "" {
        didSet {
            guard folder != oldValue else { return }
            stop?.raise()
            (stop, known, missing) = (nil, [:], [])
        }
    }
    var mayLook: () -> @Sendable (String) -> Bool = { { _ in true } }
    /// What is on the screen, by its path in the folder.
    var onScreen: () -> [String] = { [] }
    /// These have other colours than before.
    var changed: (Set<String>) -> Void = { _ in }
    private(set) var known: [String: [Tag.Color]] = [:]
    private var missing: Set<String> = []
    private var stop: StopSign?
    private static let limit = 5000

    /// None while nobody knows; then they will be asked for.
    func of(_ name: String) -> [Tag.Color] {
        if let colors = known[name] { return colors }
        missing.insert(name)
        read()
        return []
    }

    /// The tags may have been changed. The old dots stay until that is known.
    func lookAgain() {
        guard !known.isEmpty else { return }
        keepOnScreen()
        missing.formUnion(known.keys)
        read()
    }
    private func keepOnScreen() {
        let seen = Set(onScreen())
        known = known.filter { seen.contains($0.key) }
    }

    private func read() {
        guard stop == nil, !missing.isEmpty else { return }
        let stop = StopSign()
        self.stop = stop
        Work.begin()
        // A moment later, so that all rows of one drawing are read together.
        DispatchQueue.main.async { [weak self] in
            guard let self, !stop.isUp else { return Work.end() }
            let names = missing, folder = folder, mayLook = mayLook()
            missing = []
            DispatchQueue.global(qos: .userInitiated).async {
                var found: [String: [Tag.Color]] = [:]
                for name in names where !stop.isUp {
                    let path = Paths.join(folder, name)
                    found[name] = mayLook(path) ? Tag.of(path).map(\.color).filter { $0 != .none }.suffix(3) : []
                }
                let all = found
                DispatchQueue.main.async { [weak self] in
                    Work.end()
                    guard let self, !stop.isUp else { return }
                    self.stop = nil
                    let others = Set(all.filter { self.known[$0.key] ?? [] != $0.value }.keys)
                    known.merge(all) { $1 }
                    if known.count > TagDots.limit { keepOnScreen() }
                    if !others.isEmpty { changed(others) }
                    read()
                }
            }
        }
    }
}
