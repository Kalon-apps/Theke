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
#if MEASURING
if arguments.contains("--measure-copy") { MeasureCopy.run(arguments) }
#endif
if arguments.contains("--check") { exit(Check.run(surroundings) ? 0 : 1) }

MainActor.assumeIsolated {
    let paths = arguments.dropFirst().filter { !$0.hasPrefix("-") }.map { Paths.expand($0, from: FileManager.default.currentDirectoryPath, home: surroundings.home) }
    // One program for all windows: a second start from the Terminal gives its folders to the first.
    let same = Bundle.main.bundleIdentifier.map(NSRunningApplication.runningApplications(withBundleIdentifier:)) ?? []
    let isHidden = arguments.contains("--snapshot") || arguments.contains("--measure") || arguments.contains("--measure-search") || arguments.contains("--trial")
    if !isHidden, same.contains(where: { $0 != .current }) {
        let how = NSWorkspace.OpenConfiguration(), urls = (paths.isEmpty ? [surroundings.home] : paths).map { URL(fileURLWithPath: $0) }
        NSWorkspace.shared.open(urls, withApplicationAt: Bundle.main.bundleURL, configuration: how) { _, error in exit(error == nil ? 0 : 1) }
        RunLoop.main.run()
    }
    let app = NSApplication.shared
    app.setActivationPolicy(isHidden ? .prohibited : .regular)
    let program = App(surroundings, isHidden ? Outside() : RealOutside(), keepsState: !isHidden, forcedDark: arguments.contains("--dark") ? true : arguments.contains("--light") ? false : nil)
    app.delegate = program
    if arguments.contains("--snapshot") {
        #if DEBUG
        Snapshot.run(arguments, program)
        #endif
        print("pictures are made by a debug build only")
        exit(2)
    }
    if arguments.contains("--trial") {
        #if MEASURING
        Trial.run(arguments, program)
        #endif
        print("only in a build for measuring, see scripts/measure-window.sh")
        exit(2)
    }
    if arguments.contains("--measure") { Measure.run(arguments, program) }
    if arguments.contains("--measure-search") { MeasureSearch.run(arguments, program) }
    paths.forEach(program.open)
    withExtendedLifetime(program) { app.run() }
}
