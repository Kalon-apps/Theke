import AppKit
import BrowserCore

let arguments = CommandLine.arguments
let surroundings = Surroundings()

if arguments.contains("--help") {
    print("""
        \(Product.command) [FOLDER or FILE …]   opens a window for each
        \(Product.command) --check              checks config.toml and colors.toml
        \(Product.command) --keys | --settings  the pages about keys and settings
        """)
    exit(0)
}
if arguments.contains("--keys") { print(Guides.keysPage(), terminator: ""); exit(0) }
if arguments.contains("--settings") { print(Guides.settingsPage(), terminator: ""); exit(0) }
if arguments.contains("--check") { exit(Check.run(surroundings) ? 0 : 1) }

MainActor.assumeIsolated {
    let isHidden = arguments.contains("--snapshot") || arguments.contains("--measure")
    let app = NSApplication.shared
    app.setActivationPolicy(isHidden ? .prohibited : .regular)
    let program = App(surroundings, isHidden ? Outside() : RealOutside(), keepsState: !isHidden, forcedDark: arguments.contains("--dark") ? true : arguments.contains("--light") ? false : nil)
    app.delegate = program
    if arguments.contains("--snapshot") { Snapshot.run(arguments, program) }
    if arguments.contains("--measure") { Measure.run(arguments, program) }
    let paths = arguments.dropFirst().filter { !$0.hasPrefix("-") }.map { Paths.expand($0, from: FileManager.default.currentDirectoryPath, home: surroundings.home) }
    paths.forEach(program.open)
    withExtendedLifetime(program) { app.run() }
}
