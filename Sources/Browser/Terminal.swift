import AppKit
import BrowserCore

/// Opens the user's terminal in a folder: a program by its name, or a command of the user's own.
@MainActor enum Terminal {
    static func open(_ folder: String, _ settings: Settings, failed: @escaping @MainActor (String) -> Void) {
        if let program = settings.terminalCommand.first {
            let command = Process()
            command.executableURL = URL(fileURLWithPath: program)
            command.arguments = arguments(settings.terminalCommand, folder)
            command.currentDirectoryURL = URL(fileURLWithPath: folder)
            do { try command.run() } catch { failed("\(program) can't be started") }
            return
        }
        guard let app = NSWorkspace.shared.program(named: settings.terminal) else { return failed("There is no app named “\(settings.terminal)”") }
        NSWorkspace.shared.open([URL(fileURLWithPath: folder)], withApplicationAt: app, configuration: .init()) { _, error in
            guard error != nil else { return }
            DispatchQueue.main.async { failed("“\(settings.terminal)” can't open this folder") }
        }
    }

    /// The folder is one argument by itself, so a name with spaces or signs can't become a command.
    nonisolated static func arguments(_ command: [String], _ folder: String) -> [String] { command.dropFirst().map { $0.replacingOccurrences(of: "{folder}", with: folder) } }
}

extension NSWorkspace {
    func program(named name: String) -> URL? {
        if name.hasPrefix("/") { return URL(fileURLWithPath: name) }
        let places = ["/Applications", "/System/Applications", "/System/Applications/Utilities", "/Applications/Utilities", Surroundings().home + "/Applications"]
        return places.map { URL(fileURLWithPath: "\($0)/\(name).app") }.first { FileManager.default.fileExists(atPath: $0.path) }
    }
}
