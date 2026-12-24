import Darwin

/// libarchive, a part of macOS that comes without a description for programs, so the functions are described here.
/// It is loaded when the first archive is opened, not at the start.
struct Library: @unchecked Sendable {
    typealias Archive = OpaquePointer
    typealias Entry = OpaquePointer
    typealias Client = UnsafeMutableRawPointer?
    typealias ReadCall = @convention(c) (Archive, Client, UnsafeMutablePointer<UnsafeRawPointer?>) -> Int
    typealias SkipCall = @convention(c) (Archive, Client, Int64) -> Int64
    typealias SeekCall = @convention(c) (Archive, Client, Int64, Int32) -> Int64
    typealias WriteCall = @convention(c) (Archive, Client, UnsafeRawPointer?, Int) -> Int
    typealias OpenCall = @convention(c) (Archive, Client) -> Int32

    typealias Make = @convention(c) () -> OpaquePointer?
    typealias Ask = @convention(c) (OpaquePointer) -> Int32
    typealias Text = @convention(c) (OpaquePointer) -> UnsafePointer<CChar>?
    typealias Tell = @convention(c) (OpaquePointer, UnsafePointer<CChar>) -> Int32

    let version: @convention(c) () -> Int32
    let errorText: Text, format: Ask, filterCount: Ask, hasSecrets: Ask

    // Reading
    let newReader: Make, freeReader: Ask
    let setReadOptions: Tell, addPassword: Tell
    let onRead: @convention(c) (Archive, ReadCall) -> Int32, onSkip: @convention(c) (Archive, SkipCall) -> Int32, onSeek: @convention(c) (Archive, SeekCall) -> Int32
    let setClient: @convention(c) (Archive, Client) -> Int32
    let open: Ask
    let nextHeader: @convention(c) (Archive, UnsafeMutablePointer<Entry?>) -> Int32
    let nextData: @convention(c) (Archive, UnsafeMutablePointer<UnsafeRawPointer?>, UnsafeMutablePointer<Int>, UnsafeMutablePointer<Int64>) -> Int32

    // Writing
    let newWriter: Make, freeWriter: Ask, closeWriter: Ask
    let setWriteOptions: Tell
    let setBlock: @convention(c) (Archive, Int32) -> Int32, setLastBlock: @convention(c) (Archive, Int32) -> Int32
    let openWriter: @convention(c) (Archive, Client, OpenCall?, WriteCall, OpenCall?) -> Int32
    let writeHeader: @convention(c) (Archive, Entry) -> Int32
    let writeData: @convention(c) (Archive, UnsafeRawPointer?, Int) -> Int

    // One thing in an archive
    let newEntry: Make, freeEntry: @convention(c) (Entry) -> Void, clearEntry: @convention(c) (Entry) -> Entry?
    let path: Text, link: Text, twin: Text
    let kind: @convention(c) (Entry) -> UInt16, mode: @convention(c) (Entry) -> UInt16
    let size: @convention(c) (Entry) -> Int64, hasSize: Ask
    let modified: @convention(c) (Entry) -> Int, modifiedNano: @convention(c) (Entry) -> Int, hasModified: Ask
    let created: @convention(c) (Entry) -> Int, createdNano: @convention(c) (Entry) -> Int, hasCreated: Ask
    let isSecret: Ask
    let setPath: @convention(c) (Entry, UnsafePointer<CChar>) -> Void, setLink: @convention(c) (Entry, UnsafePointer<CChar>) -> Void
    let setKind: @convention(c) (Entry, UInt32) -> Void, setMode: @convention(c) (Entry, UInt16) -> Void
    let setSize: @convention(c) (Entry, Int64) -> Void
    let setModified: @convention(c) (Entry, Int, Int) -> Void, setCreated: @convention(c) (Entry, Int, Int) -> Void

    private let handle: UnsafeMutableRawPointer
    static let shared = Library()

    private init?() {
        guard let handle = dlopen("/usr/lib/libarchive.2.dylib", RTLD_LAZY | RTLD_LOCAL) else { return nil }
        self.handle = handle
        var isWhole = true
        func find<T>(_ name: String) -> T {
            let found = dlsym(handle, "archive_" + name)
            if found == nil { isWhole = false }
            // Any function will do in its place, since nothing is called when one is missing.
            return unsafeBitCast(found ?? dlsym(handle, "archive_version_number")!, to: T.self)
        }
        guard dlsym(handle, "archive_version_number") != nil else { return nil }
        version = find("version_number")
        (errorText, format, filterCount, hasSecrets) = (find("error_string"), find("format"), find("filter_count"), find("read_has_encrypted_entries"))
        (newReader, freeReader) = (find("read_new"), find("read_free"))
        (setReadOptions, addPassword) = (find("read_set_options"), find("read_add_passphrase"))
        (onRead, onSkip, onSeek, setClient) = (find("read_set_read_callback"), find("read_set_skip_callback"), find("read_set_seek_callback"), find("read_set_callback_data"))
        (open, nextHeader, nextData) = (find("read_open1"), find("read_next_header"), find("read_data_block"))
        (newWriter, freeWriter, closeWriter, setWriteOptions) = (find("write_new"), find("write_free"), find("write_close"), find("write_set_options"))
        (setBlock, setLastBlock) = (find("write_set_bytes_per_block"), find("write_set_bytes_in_last_block"))
        (openWriter, writeHeader, writeData) = (find("write_open"), find("write_header"), find("write_data"))
        (newEntry, freeEntry, clearEntry) = (find("entry_new"), find("entry_free"), find("entry_clear"))
        (path, link, twin) = (find("entry_pathname"), find("entry_symlink"), find("entry_hardlink"))
        (kind, mode, size, hasSize) = (find("entry_filetype"), find("entry_perm"), find("entry_size"), find("entry_size_is_set"))
        (modified, modifiedNano, hasModified) = (find("entry_mtime"), find("entry_mtime_nsec"), find("entry_mtime_is_set"))
        (created, createdNano, hasCreated) = (find("entry_birthtime"), find("entry_birthtime_nsec"), find("entry_birthtime_is_set"))
        isSecret = find("entry_is_encrypted")
        (setPath, setLink) = (find("entry_set_pathname_utf8"), find("entry_set_symlink_utf8"))
        (setKind, setMode, setSize) = (find("entry_set_filetype"), find("entry_set_perm"), find("entry_set_size"))
        (setModified, setCreated) = (find("entry_set_mtime"), find("entry_set_birthtime"))
        guard isWhole else { return nil }
    }

    /// Switches one of its abilities on, by name. False if this macOS doesn't have it.
    func allow(_ what: String, _ archive: Archive) -> Bool {
        guard let found = dlsym(handle, "archive_" + what) else { return false }
        return unsafeBitCast(found, to: Ask.self)(archive) == Code.ok
    }

    enum Code {
        static let end: Int32 = 1, ok: Int32 = 0, again: Int32 = -10, warning: Int32 = -20, failed: Int32 = -25, fatal: Int32 = -30
    }
}

/// Why an archive can't be read.
public enum ArchiveTrouble: Error, Equatable, Sendable {
    /// Something else, or a kind that is not known here.
    case noArchive
    case damaged
    /// An archive, but macOS has nothing to unpack it with.
    case unknownPacking
    case needsPassword, wrongPassword
}
