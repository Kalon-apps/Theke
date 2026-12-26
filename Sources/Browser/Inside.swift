import Archives
import BrowserCore
import Darwin
import FileWorker
import Foundation
import ImageIO

/// Archives as if they were folders: "photos.zip/holiday" is a path like any other. It only reads, and never on the main thread.
enum Inside {
    /// Return opens these here. Any other file can be looked into by the command for it.
    private static let endings: Set = ["zip", "tar", "gz", "tgz", "taz", "z", "bz2", "tbz", "tbz2", "xz", "txz", "lzma", "tlz", "7z", "rar", "cpio", "lha", "lzh", "cab", "deb"]
    static func opens(_ ending: String, _ entry: Entry) -> Bool { endings.contains(ending) && entry.isReadableFile }

    // MARK: What was read

    /// The last ones, kept as long as somebody looks at one.
    private final class Shelf: @unchecked Sendable {
        struct Print: Equatable { let path: String, disk: dev_t, number: ino_t, size: off_t, changed: Int, changedNano: Int }
        private let lock = NSLock()
        private var kept: [(print: Print, contents: ArchiveContents)] = []
        subscript(_ print: Print) -> ArchiveContents? { lock.lock(); defer { lock.unlock() }; return kept.first { $0.print == print }?.contents }
        func keep(_ print: Print, _ contents: ArchiveContents) {
            lock.lock()
            defer { lock.unlock() }
            // One that was changed is another one.
            kept.removeAll { $0.print.path == print.path }
            kept = kept.suffix(3) + [(print, contents)]
        }
        func clear() { lock.lock(); defer { lock.unlock() }; kept = [] }
        var isEmpty: Bool { lock.lock(); defer { lock.unlock() }; return kept.isEmpty }
    }
    private static let shelf = Shelf()
    static func forget() { if !shelf.isEmpty { DispatchQueue.global(qos: .utility).async { shelf.clear() } } }
    static var keepsNothing: Bool { shelf.isEmpty }

    private static func contents(_ path: String, _ goOn: @escaping () -> Bool) throws -> ArchiveContents {
        try open(path) { file, s in
            let print = Shelf.Print(path: path, disk: s.st_dev, number: s.st_ino, size: s.st_size, changed: s.st_mtimespec.tv_sec, changedNano: s.st_mtimespec.tv_nsec)
            if let known = shelf[print] { return known }
            let new = try ArchiveContents(file, name: Paths.name(path), goOn: goOn)
            shelf.keep(print, new)
            return new
        }
    }
    private static func open<T>(_ path: String, _ work: (Int32, stat) throws -> T) throws -> T {
        Fence.check(path)
        var s = stat()
        // Only looking must not fetch anything from iCloud.
        if stat(path, &s) == 0, s.st_flags & UInt32(SF_DATALESS) != 0 { throw ReadError.archive(path, why: "it is stored in iCloud and not downloaded") }
        let file = Darwin.open(path, O_RDONLY | O_NONBLOCK | O_CLOEXEC)
        guard file >= 0 else { throw errno == EACCES || errno == EPERM ? ReadError.archive(path, why: "you don't have permission") : ReadError.other(errno) }
        defer { close(file) }
        guard fstat(file, &s) == 0, s.st_mode & S_IFMT == S_IFREG else { throw ReadError.notAFolder }
        do { return try work(file, s) }
        catch is ArchiveContents.Stopped { throw ReadError.stopped }
        catch ArchiveTrouble.needsPassword { throw ReadError.archive(path, why: nil) }
        catch let trouble as ArchiveTrouble { throw ReadError.archive(path, why: Trouble(trouble).reason) }
        catch let error as SystemError { throw ReadError.other(error.number) }
    }

    // MARK: Folders in it

    /// The file on the way of a path, and the way that goes on in it. Nil if there is none.
    private static func split(_ path: String) -> (file: String, way: String)? {
        Fence.check(path)
        var here = path, s = stat()
        while stat(here, &s) != 0 {
            guard errno == ENOTDIR, let up = Paths.parent(here) else { return nil }
            here = up
        }
        return s.st_mode & S_IFMT == S_IFREG ? (here, String(path.dropFirst(here.count + 1))) : nil
    }

    static func read(_ path: String, goOn: () -> Bool) throws -> Listing {
        guard let (file, way) = split(path) else { throw ReadError.notAFolder }
        return try withoutActuallyEscaping(goOn) { goOn in
            guard let children = try contents(file, goOn).children(of: way) else { throw ReadError.missing }
            var listing = Listing()
            listing.archive = file
            for (i, child) in children.enumerated() { listing.append(entry(child, i), name: child.name) }
            return listing
        }
    }
    private static func entry(_ child: ArchiveContents.Child, _ i: Int) -> Entry {
        var flags: Entry.Flags = switch child.kind {
        case .folder: .folder
        case .link: .link
        case .special: .special
        case .file: child.mode & 0o111 == 0 ? [] : .executable
        }
        if child.name.hasPrefix(".") { flags.insert(.hidden) }
        // Items in an archive have no numbers of their own.
        return Entry(id: UInt64(i) + 1, size: child.size, modified: UInt32(clamping: child.modified), created: UInt32(clamping: child.created), flags: flags)
    }

    /// Names in a folder of an archive and in everything below it, what is near first.
    static func search(_ path: String, _ query: Query, _ options: TreeSearch.Options, goOn: @escaping () -> Bool) -> TreeSearch.Result {
        var result = TreeSearch.Result(), waiting = [""], next = 0, number = 0
        // What is in the files would have to be unpacked first, and tags don't belong to an archive's list.
        guard !query.needsFiles, let (file, start) = split(path), let all = try? contents(file, goOn) else { return result }
        while next < waiting.count, result.found.count < options.limit, goOn() {
            let place = waiting[next]
            next += 1
            for child in all.children(of: [start, place].filter { !$0.isEmpty }.joined(separator: "/")) ?? [] where options.showHidden || !child.name.hasPrefix(".") {
                if child.kind == .folder { waiting.append(place.isEmpty ? child.name : place + "/" + child.name) }
                number += 1
                guard query.names.accepts(child.name) else { continue }
                var one = Listing()
                one.append(entry(child, number), name: child.name)
                if query.accepts(one, 0) { result.found.append(one.entries[0], name: child.name, in: place) }
            }
        }
        result.reachedLimit = result.found.count >= options.limit
        return result
    }

    // MARK: Preview

    /// Larger pictures are not looked at, and no more than this is unpacked to get to a file.
    private static let mostPicture = 32 << 20, mostBefore: Int64 = 256 << 20

    static func preview(_ item: PreviewLoader.Item, in archive: String, _ settings: Settings, side: CGFloat, goOn: @escaping () -> Bool) -> Preview {
        let e = item.entry, wording = settings.wording, way = String(item.path.dropFirst(archive.count + 1))
        var p = Preview(name: item.name, symbol: item.kind.symbol, symbolRole: item.kind.family == .folder ? .folder : .file)
        p.facts.append(("Kind", item.kind.name))
        let all = try? contents(archive, goOn)
        if e.flags.contains(.folder) {
            if let children = all?.children(of: way) { p.facts.append(("Contains", Wording.count(children.count, "item"))) }
        } else if e.isReadableFile, !e.flags.contains(.link) {
            p.facts.append(("Size", wording.size(e.size)))
            let folder = Paths.parent("/" + way).map { String($0.dropFirst()) } ?? "", child = all?.children(of: folder)?.first { $0.name == item.name }
            if child?.isSecret == true { p.note = "Password-protected." } else if let child, child.before < mostBefore { look(item, way, child.older, archive, &p, settings, side, goOn) }
        }
        if e.modified > 0 { p.facts.append(("Modified", wording.exactDate(e.modified))) }
        if e.created > 0 { p.facts.append(("Created", wording.exactDate(e.created))) }
        return p
    }
    /// The picture or the text of a file, which is unpacked into memory for it.
    private static func look(_ item: PreviewLoader.Item, _ way: String, _ older: Int, _ archive: String, _ p: inout Preview, _ settings: Settings, _ side: CGFloat, _ goOn: @escaping () -> Bool) {
        func bytes(_ most: Int) -> [UInt8]? { try? open(archive) { file, _ in try ArchiveContents.read(way, after: older, from: file, name: Paths.name(archive), most: most, goOn: goOn) } }
        if settings.previewPictures, item.kind.family == .picture, item.entry.size <= mostPicture {
            guard let bytes = bytes(mostPicture), let source = CGImageSourceCreateWithData(Data(bytes) as CFData, nil) else { return }
            p.picture = CGImageSourceCreateThumbnailAtIndex(source, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: Int(side * 2.7)] as CFDictionary)
        } else if settings.previewText, PreviewLoader.mayBeText(item), let piece = bytes(TextReader.limit) {
            p.text = TextReader.lines(piece, isWhole: piece.count < TextReader.limit)
            p.isMarkdown = ["md", "markdown"].contains(item.ending)
        }
    }
}

extension Command {
    /// Whether it makes sense for something that is still in an archive.
    var worksInArchive: Bool {
        switch info.group {
        case .moving, .going, .finding, .selecting, .sorting, .tabs, .program: true
        case .looking: ![.quick_preview, .show_info, .folder_sizes].contains(self)
        case .files: [.look_inside, .copy_path, .copy_name, .show_menu].contains(self)
        case .changing: [.extract, .extract_to, .undo, .redo, .stop_change, .pause_change].contains(self)
        }
    }
}

extension BrowserController {
    /// Whether this path leads into an archive that is open here.
    func isInArchive(_ path: String) -> Bool {
        panes.contains { pane in [pane, pane.beside].contains { $0?.archive.map { Paths.isInside(path, $0) } == true } }
    }
    func sayTakeOut() {
        let key = app.keyMap.keys(for: .extract).first.map { $0.spelled }
        say("This item is in an archive. " + (key.map { "\($0) extracts it" } ?? "Extract it first"))
    }
}
