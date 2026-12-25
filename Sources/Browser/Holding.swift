import BrowserCore
import FileWorker

/// The question before something is taken off that holds an item where it is, and the words for what can't be done at all.
extension BrowserController {
    /// What is done with the items, as in "can't be … because".
    private func done(by change: Change) -> String? {
        switch change {
        case .trash: "moved to the Trash"
        case .move, .gather: "moved"
        case .rename, .renameMany: "renamed"
        case .deleteForGood, .emptyTrash: "deleted"
        default: nil
        }
    }
    private func paths(of change: Change) -> [String] {
        switch change {
        case .trash(let paths), .move(let paths, _), .gather(let paths, _, _), .deleteForGood(let paths), .emptyTrash(let paths): paths
        case .rename(let path, _): [path]
        case .renameMany(let all): all.map(\.path)
        default: []
        }
    }

    /// What holds them, and what follows from it. `all`: how many items the question is about.
    func lines(about held: Held, of all: Int) -> [(name: String, text: String)] {
        guard !held.protected.isEmpty else { return [] }
        let isOne = held.protected.count == 1, what = all == 1 ? "this \(held.areFolders ? "folder" : "item")" : names(held.protected)
        return [("", "macOS protects \(what)." + (held.areFolders ? " Apps that use \(isOne ? "it" : "them") may create \(isOne ? "it" : "them") again." : ""))]
    }
    /// “a”, “b” and 3 more.
    private func names(_ paths: [String]) -> String {
        let shown = paths.prefix(paths.count > 3 ? 2 : 3).map { "“\(Wording.brief(Paths.name($0)))”" }, more = paths.count - shown.count
        let all = shown + (more > 0 ? ["\(Wording.grouped(more)) more"] : [])
        return all.count == 1 ? all[0] : all.dropLast().joined(separator: ", ") + " and " + all.last!
    }

    /// Asked while the change waits. Nothing has been done yet.
    func ask(_ held: Held, for change: Change, answer: @escaping (Bool) -> Void) {
        let all = paths(of: change)
        ask(.init(title: "Move \(what(all)) to the Trash?", lines: lines(about: held, of: all.count), answers: [
            .init(title: "Move to Trash", key: "return") { _ in answer(true) },
            .init(title: "Cancel", key: "escape") { _ in answer(false) },
        ], isOfChange: true), isAsked: false)
    }

    /// A whole sentence for what is never done, whoever asks.
    func refusal(_ problem: Outcome.Problem, _ change: Change?) -> String? {
        guard problem.trouble == .forbidden, let change, let done = done(by: change), let path = paths(of: change).first(where: { Paths.name($0) == problem.name }) else { return nil }
        let why: String
        switch Paths.parent(path) {
        case _ where path == app.surroundings.home: why = "it is your home folder"
        case "/Volumes": why = "it is a disk"
        case "/Users": why = "it is the home folder of another user"
        default: why = "macOS needs it"
        }
        return "“\(problem.name)” can't be \(done) because \(why)"
    }
}
