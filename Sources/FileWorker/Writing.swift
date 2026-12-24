import Archives
import Darwin
import Foundation

/// Files that are not copies: written piece by piece, with dates, permissions and marks that come from somewhere else.
extension Hand {
    // MARK: Files

    /// Open for writing, and only for its owner until it is done, unless it is hidden in a folder of ours anyway.
    func newFile(_ name: String, in folder: Folder, mode: mode_t = 0o600) throws -> Int32 {
        try check(folder, name, "file")
        let file = openat(folder.descriptor, name, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, mode)
        guard file >= 0 else { throw Trouble(errno) }
        return file
    }
    /// At a place in the file, or behind what was written before.
    func put(_ bytes: UnsafeRawBufferPointer, to file: Int32, at place: Int64?) throws {
        beforeChange?("write")
        var done = 0
        while done < bytes.count {
            let from = bytes.baseAddress! + done, left = bytes.count - done
            let count = place.map { pwrite(file, from, left, $0 + Int64(done)) } ?? write(file, from, left)
            if count < 0 { if errno == EINTR { continue }; throw Trouble(errno) }
            done += count
        }
    }
    func stretch(_ file: Int32, to size: Int64) throws { if ftruncate(file, size) != 0 { throw Trouble(errno) } }

    /// Dates and permissions, when nothing more is written. Some disks have no place for them, which is no reason to fail.
    func finish(_ file: Int32, _ mode: UInt16, _ item: ArchiveReader.Item) {
        dates(item).map { created, changed in setDates(created, changed) { fsetattrlist(file, $0, $1, $2, 0) } }
        fchmod(file, mode_t(mode & 0o777))
    }
    private func dates(_ item: ArchiveReader.Item) -> (created: timespec, changed: timespec)? {
        // Few archives know when a file was made. It was there when it was changed.
        (item.modified ?? item.created).map { (item.created ?? $0, $0) }
    }

    /// A new file with these bytes, which are on the disk when this returns.
    func makeFile(_ name: String, in folder: Folder, holding data: Data, _ course: Course) throws {
        let file = try newFile(name, in: folder)
        defer { close(file) }
        course.total = Int64(data.count) + 1
        course.name = name
        course.hasWritten = true
        try data.withUnsafeBytes { bytes in
            for start in stride(from: 0, to: bytes.count, by: 1 << 20) {
                let piece = UnsafeRawBufferPointer(rebasing: bytes[start..<min(start + (1 << 20), bytes.count)])
                try put(piece, to: file, at: nil)
                try course.add(Int64(piece.count))
            }
        }
        fchmod(file, 0o644)
        beforeChange?("sync")
        if fsync(file) != 0 { throw Trouble(errno) }
    }

    // MARK: Links

    func finishLink(_ name: String, in folder: Folder, _ item: ArchiveReader.Item) {
        dates(item).map { created, changed in setDates(created, changed) { setattrlistat(folder.descriptor, name, $0, $1, $2, UInt32(FSOPT_NOFOLLOW)) } }
    }

    // MARK: Marks

    static let downloadMark = "com.apple.quarantine"
    /// Not those that macOS gives each file by itself, and none that would change what macOS thinks of the file or what is in it.
    static func isForAll(_ mark: String) -> Bool { !ownMarks.contains(mark) && mark != "com.apple.decmpfs" && !mark.hasPrefix("com.apple.system.") }

    func mark(_ file: Int32, _ marks: [Archives.Marks.Mark]) { for (name, value) in marks { fsetxattr(file, name, value, value.count, 0, 0) } }
    /// One that is there already, perhaps with permissions that don't allow it.
    func mark(_ name: String, in folder: Folder, _ facts: Facts, _ marks: [Archives.Marks.Mark]) {
        guard facts.kind == .file || facts.kind == .folder else { return }
        let isClosed = facts.mode & 0o600 != 0o600
        if isClosed { try? setMode(name, in: folder, facts.mode | 0o600) }
        let file = openat(folder.descriptor, name, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        if file >= 0 {
            mark(file, marks)
            // A resource fork changes the date of its file.
            setDates(facts.created, facts.changed) { fsetattrlist(file, $0, $1, $2, 0) }
            close(file)
        }
        if isClosed { try? setMode(name, in: folder, facts.mode) }
    }

    // MARK: Reading an archive

    /// Opens an archive, also through a link. The caller closes it.
    func archive(_ path: String) throws -> (folder: Folder, name: String, file: Int32, facts: Facts) {
        var (parent, name) = Worker.split(path), folder = try Folder(parent)
        if try folder.facts(name)?.kind == .link {
            guard let real = realpath(folder.path(name), nil) else { throw Trouble(errno) }
            defer { free(real) }
            (parent, name) = Worker.split(String(cString: real))
            folder = try Folder(parent)
        }
        guard let facts = try folder.facts(name) else { throw Trouble.notThere }
        guard facts.kind == .file else { throw Trouble.noArchive }
        let file = openat(folder.descriptor, name, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard file >= 0 else { throw Trouble(errno) }
        return (folder, name, file, facts)
    }
}

extension Folder {
    /// How many bytes are free on its disk right now.
    var room: Int64 {
        var s = statfs()
        return fstatfs(descriptor, &s) == 0 ? Int64(s.f_bavail) * Int64(s.f_bsize) : 0
    }
    /// With what macOS frees by itself when it is needed, for example its own copies of things in iCloud.
    var mostRoom: Int64 { max(room, (try? URL(fileURLWithPath: path).resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage) ?? 0) }
}
