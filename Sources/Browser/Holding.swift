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
        case .putBack(let all): all.map(\.path)
        default: []
        }
    }

    /// "Move “a” to the Trash?", or as the Finder asks about a single locked item. `verb`: what the button says.
    func title(_ paths: [String], _ held: Held = Held(), _ change: Change) -> (title: String, verb: String) {
        let (verb, before, after) = switch change {
        case .trash: ("Move to Trash", "Move", " to the Trash")
        case .rename, .renameMany: ("Rename", "Rename", "")
        case .deleteForGood, .emptyTrash: ("Delete", "Delete", " permanently")
        case .putBack: ("Put Back", "Put", " back")
        default: ("Move", "Move", "")
        }
        if paths.count == 1, held == Held(locked: held.locked), are(held.locked, paths) { return ("\(what(paths)) is locked. \(before) it\(after) anyway?", verb) }
        return ("\(before) \(what(paths))\(after)?", verb)
    }

    /// The same items, also when the way to them leads through a link.
    private func are(_ held: [String], _ all: [String]) -> Bool { held.map(Paths.name) == all.map(Paths.name) }

    /// What holds them, and what follows from it. `all`: the items the question is about.
    func lines(about held: Held, of all: [String], isDeleting: Bool = false) -> [(name: String, text: String)] {
        func these(_ paths: [String], _ one: String) -> String { all.count == 1 && self.are(paths, all) ? one : names(paths) }
        func are(_ paths: [String]) -> String { paths.count == 1 ? "is" : "are" }
        var lines: [String] = []
        if !held.protected.isEmpty {
            let it = held.protected.count == 1 ? "it" : "them"
            lines.append("macOS protects \(these(held.protected, held.areFolders ? "this folder" : "this item"))." + (held.areFolders ? " Apps that use \(it) may create \(it) again." : ""))
        }
        // One alone is said in the title.
        if !held.locked.isEmpty, isDeleting || all.count > 1 || !self.are(held.locked, all) || held != Held(locked: held.locked) { lines.append(these(held.locked, "It").prefix(1).uppercased() + these(held.locked, "It").dropFirst() + " \(are(held.locked)) locked.") }
        if !held.readOnly.isEmpty { lines.append("The folder\(held.readOnly.count == 1 ? "" : "s") \(names(held.readOnly)) \(are(held.readOnly)) read-only.") }
        if !held.inside.isEmpty { lines.append("\(names(held.inside)) contain\(held.inside.count == 1 ? "s" : "") locked or protected items.") }
        return lines.map { ("", $0) }
    }
    /// “a”, “b” and 3 more.
    private func names(_ paths: [String]) -> String {
        let shown = paths.prefix(paths.count > 3 ? 2 : 3).map { "“\(Wording.brief(Paths.name($0)))”" }, more = paths.count - shown.count
        let all = shown + (more > 0 ? ["\(Wording.grouped(more)) more"] : [])
        return all.count == 1 ? all[0] : all.dropLast().joined(separator: ", ") + " and " + all.last!
    }

    /// Asked while the change waits. Nothing has been done to these items yet.
    func ask(_ held: Held, for change: Change, answer: @escaping (Bool) -> Void) {
        let all = paths(of: change), isDeleting = if case .deleteForGood = change { true } else if case .emptyTrash = change { true } else { false }
        // Found on the way, it is about these alone.
        let about = held.inside.isEmpty ? all : held.inside, (title, verb) = title(about, held, change)
        let cancel = QuestionView.Answer(title: "Cancel", key: "escape") { _ in answer(false) }, go = QuestionView.Answer(title: verb, key: isDeleting ? "y" : "return") { _ in answer(true) }
        ask(.init(title: title, lines: lines(about: held, of: about, isDeleting: isDeleting) + (isDeleting ? [("", "This can't be undone.")] : []), answers: isDeleting ? [cancel, go] : [go, cancel], isOfChange: true), isAsked: false)
    }

    /// A whole sentence for what is never done, whoever asks.
    func refusal(_ problem: Outcome.Problem, _ change: Change?) -> String? {
        guard [.forbidden, .sealed].contains(problem.trouble), let change, let done = done(by: change), let path = paths(of: change).first(where: { Paths.name($0) == problem.name }) else { return nil }
        if problem.trouble == .sealed { return "“\(problem.name)” can't be \(done) because \(problem.trouble.reason)" }
        let why: String
        switch Paths.parent(path) {
        case _ where path == app.surroundings.home: why = "it is your home folder"
        case "/Volumes": why = "it is a disk"
        case "/Users" where problem.name != "Shared": why = "it is the home folder of another user"
        default: why = "macOS needs it"
        }
        return "“\(problem.name)” can't be \(done) because \(why)"
    }
}
