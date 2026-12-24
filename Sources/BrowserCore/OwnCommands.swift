/// A command of the user's own, from commands.toml: a program that is started for the chosen files.
/// No shell stands between, so no name of a file can ever become a command.
public struct OwnCommand: Equatable, Sendable {
    public var name: String
    /// The program and what it is given. "{folder}" is the folder that is shown, "{file}" the one chosen file, and
    /// "{files}", as an argument of its own, all chosen ones.
    public var run: [String]
    public var key: KeyChord?

    public var program: String { run[0] }

    public struct Unfit: Error, Equatable { public let why: String }
    /// What the program is given. Each text is one argument, whatever is in it.
    public func arguments(files: [String], folder: String) throws(Unfit) -> [String] {
        var all: [String] = []
        for argument in run.dropFirst() {
            if argument == "{files}" || argument.contains("{file}") {
                guard !files.isEmpty else { throw Unfit(why: "choose a file first") }
            }
            if argument == "{files}" { all += files; continue }
            if argument.contains("{file}"), files.count > 1 { throw Unfit(why: "it takes one file") }
            all.append(OwnCommand.fill(argument, ["{folder}": folder, "{file}": files.first ?? ""]))
        }
        return all
    }
    /// In one pass, so that a name that looks like a placeholder stays a name.
    private static func fill(_ text: String, _ values: [String: String]) -> String {
        var done = "", rest = Substring(text)
        while !rest.isEmpty {
            if let (mark, value) = values.first(where: { rest.hasPrefix($0.key) }) {
                done += value
                rest = rest.dropFirst(mark.count)
            } else { done.append(rest.removeFirst()) }
        }
        return done
    }

    /// The commands in the order of the file. `taken` are the keys that Theke has.
    public static func parse(_ text: String, home: String, taken: KeyMap) throws -> [OwnCommand] {
        let document: (values: [String: TOMLValue], lines: [String: Int])
        do { document = try TOMLParser.parse(text) } catch let error as TOMLError { throw Mistakes(error) }
        var commands: [OwnCommand] = [], mistakes: [(key: String, message: String)] = []
        // A section has no line of its own; the first of its lines stands for it.
        var lines = document.lines
        for section in document.values.keys { lines[section] = document.lines.filter { $0.key.hasPrefix(section + ".") }.values.min() ?? lines[section] ?? 1 }
        for (section, value) in document.values.sorted(by: { (lines[$0.key] ?? 0, $0.key) < (lines[$1.key] ?? 0, $1.key) }) {
            guard let table = value.table else {
                mistakes.append((section, "\"\(section)\" stands outside of a section such as [shrink]"))
                continue
            }
            for name in table.keys where !["name", "run", "key"].contains(name) {
                mistakes.append((section + "." + name, "a command has \"name\", \"run\" and \"key\", not \"\(name)\""))
            }
            guard let name = table["name"]?.string, !name.isEmpty else { mistakes.append((section, "[\(section)] needs a name = \"…\"")); continue }
            let parts = table["run"]?.array ?? []
            var run = parts.compactMap(\.string)
            guard !run.isEmpty, run.count == parts.count else { mistakes.append((section + ".run", "\"run\" must be a list: the program, then what it is given")); continue }
            if run[0].hasPrefix("~/") { run[0] = home + run[0].dropFirst() }
            guard run[0].hasPrefix("/") else { mistakes.append((section + ".run", "the program must be a whole path, such as \"/usr/bin/open\" or \"~/bin/mine\"")); continue }
            if run.dropFirst().contains(where: { $0 != "{files}" && $0.contains("{files}") }) {
                mistakes.append((section + ".run", "\"{files}\" must stand alone, as an argument of its own"))
                continue
            }
            var command = OwnCommand(name: name, run: run)
            if let value = table["key"] {
                let chord = value.string.flatMap(KeyChord.init)
                let isFree = chord.map { !$0.modifiers.isDisjoint(with: [.command, .control]) || $0.key.first == "f" && $0.key.count > 1 } == true
                if let chord, isFree, taken.commands(collidingWith: [chord]).isEmpty, !commands.contains(where: { $0.key == chord }) { command.key = chord }
                else { mistakes.append((section + ".key", !isFree ? "a key of your own needs cmd or ctrl, such as \"cmd+shift+y\", or is an F key" : "this key is already used")) }
            }
            commands.append(command)
        }
        if let all = Mistakes(mistakes, lines: lines) { throw all }
        return commands
    }
}
