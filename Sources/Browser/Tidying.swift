import AppKit
import BrowserCore
import FileWorker

/// Renaming many, folders around files, aliases and links, and the Trash.
extension BrowserController {
    func tidy(_ command: Command) {
        // First the answer, then something new; and a key that is held down does it once.
        guard question == nil, !isKeyHeld else { return }
        switch command {
        case .folder_with_selection:
            guard let paths = chosen() else { return }
            askName("New folder with \(what(paths))") { .gather(paths, in: $0, name: $1) }
        case .make_alias, .make_link:
            guard let paths = chosen() else { return }
            // Beside the originals, or here if they were found in several folders.
            let beside = Set(paths.compactMap(Paths.parent)), folder = beside.count == 1 ? beside.first! : pane.folder
            start(command == .make_alias ? .alias(paths, to: folder) : .link(paths, to: folder))
        default: break
        }
    }

    /// An alias leads on: into its folder, or to its file. `asItIs` opens what is none.
    func follow(_ path: String, asItIs: @escaping @MainActor () -> Void) {
        Work.begin()
        DispatchQueue.global(qos: .userInitiated).async {
            let alias = AskDisk.alias(path)
            DispatchQueue.main.async {
                MainActor.assumeIsolated { [weak self] in
                    Work.end()
                    guard let self else { return }
                    switch alias {
                    case .none: asItIs()
                    case .lost: say("There is nothing where “\(Paths.name(path))” leads")
                    case .folder(let target): go(target)
                    case .file(let target): app.outside.open(URL(fileURLWithPath: target, isDirectory: false), with: nil) { _, _ in }
                    }
                }
            }
        }
    }
}

extension AskDisk {
    enum Alias: Sendable { case none, lost, folder(String), file(String) }
    /// Whether this is an alias, and where it leads.
    static func alias(_ path: String) -> Alias {
        Fence.check(path)
        let url = URL(fileURLWithPath: path, isDirectory: false)
        guard (try? url.resourceValues(forKeys: [.isAliasFileKey]))?.isAliasFile == true else { return .none }
        // It may lead to a disk that isn't connected; that is no reason for macOS to ask anything.
        guard let target = try? URL(resolvingAliasFileAt: url, options: [.withoutUI, .withoutMounting]) else { return .lost }
        switch what(target.path) {
        case .folder: return .folder(target.path)
        case .file: return .file(target.path)
        case .nothing: return .lost
        }
    }
}
