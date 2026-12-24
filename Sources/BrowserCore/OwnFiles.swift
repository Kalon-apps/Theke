import Foundation

/// The only part that writes to the disk, and it knows only the program's own three files.
/// There is no way to give it another path.
public struct OwnFiles: Sendable {
    public enum File: Sendable { case config, pins, state }
    private let surroundings: Surroundings
    public init(_ surroundings: Surroundings) {
        for folder in [surroundings.home, surroundings.settingsFolder] { Fence.check(folder) }
        self.surroundings = surroundings
    }

    public func path(_ file: File) -> String {
        switch file {
        case .config: return surroundings.configFile
        case .pins: return surroundings.pinsFile
        case .state: return surroundings.stateFolder + "/state.json"
        }
    }

    public func read(_ file: File) -> Data? { FileManager.default.contents(atPath: path(file)) }

    /// The names of the user's own palettes, and one of them.
    public func palettes() -> [String] {
        let all = (try? FileManager.default.contentsOfDirectory(atPath: surroundings.palettesFolder)) ?? []
        return all.filter { $0.hasSuffix(".json") && !$0.hasPrefix(".") }.map { String($0.dropLast(5)) }.sorted()
    }
    public func palette(_ name: String) -> PalettePair? {
        let path = surroundings.palettesFolder + "/" + name + ".json"
        Fence.check(path)
        return FileManager.default.contents(atPath: path).flatMap { PalettePair.read($0) }
    }

    /// Writes a new file and puts it in place in one step, so a crash never leaves half a file.
    /// If the file is a link, as with settings kept in another folder, the link stays and its target is written.
    public func write(_ file: File, _ data: Data) throws {
        let url = URL(fileURLWithPath: path(file))
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url.resolvingSymlinksInPath(), options: .atomic)
    }

    /// Makes config.toml with every setting in it, switched off. Never touches one that is there.
    public func createConfigIfMissing() throws {
        let url = URL(fileURLWithPath: path(.config))
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        do { try Data(Guides.startingFile().utf8).write(to: url, options: .withoutOverwriting) } catch CocoaError.fileWriteFileExists {}
    }
}
