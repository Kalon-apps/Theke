import BrowserCore
import Foundation

/// What the disk must be asked for item by item, such as tags: only for what one view draws, when a row is first drawn, away from the main thread.
@MainActor final class OnDemand<Value: Equatable & Sendable> {
    private let nothing: Value
    /// Reads one item. It is told whether macOS would not ask the user about that place.
    var ask: @Sendable (_ path: String, _ mayLook: Bool) -> Value
    init(_ nothing: Value, _ ask: @escaping @Sendable (String, Bool) -> Value) { (self.nothing, self.ask) = (nothing, ask) }

    var folder = "" {
        didSet {
            if folder != oldValue { forget() }
        }
    }
    func forget() {
        stop?.raise()
        (stop, known, missing) = (nil, [:], [])
    }
    var mayLook: () -> @Sendable (String) -> Bool = { { _ in true } }
    /// What is on the screen, by its path in the folder.
    var onScreen: () -> [String] = { [] }
    /// These have other values than before.
    var changed: (Set<String>) -> Void = { _ in }
    private(set) var known: [String: Value] = [:]
    private var missing: Set<String> = []
    private var stop: StopSign?
    private let limit = 5000

    /// None while nobody knows; then they will be asked for.
    func of(_ name: String) -> Value {
        if let value = known[name] { return value }
        missing.insert(name)
        read()
        return nothing
    }

    /// The tags may have been changed. The old ones stay until that is known.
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
            let names = missing, folder = folder, mayLook = mayLook(), ask = ask
            missing = []
            DispatchQueue.global(qos: .userInitiated).async {
                var found: [String: Value] = [:]
                for name in names where !stop.isUp {
                    let path = Paths.join(folder, name)
                    found[name] = ask(path, mayLook(path))
                }
                let all = found
                DispatchQueue.main.async { [weak self] in
                    Work.end()
                    guard let self, !stop.isUp else { return }
                    self.stop = nil
                    let others = Set(all.filter { self.known[$0.key] ?? self.nothing != $0.value }.keys)
                    known.merge(all) { $1 }
                    if known.count > limit { keepOnScreen() }
                    if !others.isEmpty { changed(others) }
                    read()
                }
            }
        }
    }
}
