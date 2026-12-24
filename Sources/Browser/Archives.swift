import AppKit
import BrowserCore
import FileWorker

/// Making archives and taking files out of them: the questions before and the words after.
extension BrowserController {
    func archive(_ command: Command) {
        guard question == nil, !isKeyHeld, let paths = chosen() else { return }
        switch command {
        case .compress: start(.compress(paths, to: Paths.join(place(of: paths), archiveName(paths) + ".zip"), .zip))
        case .extract: extract(paths, to: place(of: paths))
        default: break
        }
    }
    /// The folder they are all in. What was found in several folders belongs to the one that is shown.
    private func place(of paths: [String]) -> String {
        guard let folder = Paths.parent(paths[0]), paths.allSatisfy({ Paths.parent($0) == folder }) else { return pane.folder }
        return folder
    }
    private func archiveName(_ paths: [String]) -> String { paths.count == 1 ? Paths.name(paths[0]) : "Archive" }

    /// Asks for the password of those that have one.
    func extract(_ archives: [String], to folder: String, only: [String]? = nil, password: String? = nil) {
        let acts = acts, began = DispatchTime.now()
        changes.start(.extract(archives, to: folder, only: only, password: password), in: self) { [weak self] outcome in
            guard let self else { return }
            var rest = outcome, locked: [(path: String, isWrong: Bool)] = []
            rest.problems.removeAll { problem in
                guard case .password(let isWrong) = problem.trouble, let path = archives.first(where: { Paths.name($0) == problem.name }) else { return false }
                locked.append((path, isWrong))
                return true
            }
            let isAlone = acts == self.acts
            if locked.isEmpty || rest.count > 0 || !rest.problems.isEmpty { finished(rest, "", isAlone: isAlone, since: began) } else { showStatus() }
            for one in locked { askPassword(one.path, one.isWrong, isAsked: isAlone) { [weak self] in self?.extract([one.path], to: folder, only: only, password: $0) } }
        }
    }
    private func askPassword(_ path: String, _ isWrong: Bool, isAsked: Bool, _ then: @escaping (String) -> Void) {
        ask(.init(title: "“\(Paths.name(path))” needs a password", lines: isWrong ? [("", "That password was not right.")] : [], answers: [
            .init(title: "Extract", key: "return", check: { view in
                if view.typed.isEmpty { view.complaint = "Type the password, or Esc to leave it" }
                return !view.typed.isEmpty
            }) { view in if let view { then(view.typed) } },
            .init(title: "Cancel", key: "escape") { _ in },
        ], field: ("", "Password"), isSecret: true), isAsked: isAsked)
    }
}
