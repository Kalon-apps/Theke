import Darwin

/// Why something could not be done.
public enum Trouble: Error, Equatable, Sendable {
    case notThere, taken, noPermission, full, readOnly, locked, tooLong, stopped
    /// The path belongs to macOS or is a whole disk, so this program never touches it.
    case forbidden
    /// A folder can't go into itself.
    case intoItself
    /// Someone wrote to it while it was being copied.
    case changedMeanwhile
    /// Undo found something else than it left there.
    case changedSince
    /// Moved to another disk, but the original was saved anew at the last moment, so both are kept.
    case originalStays
    /// Deleted for good.
    case gone
    /// The copy on the other disk is not the same as the original.
    case differs
    /// Tags or other marks would be lost on the other disk.
    case losesMarks
    /// A pipe or the like, by its name.
    case special(String)
    case badName, slash, colon
    case noTrash
    /// macOS lets this program put things into the Trash, but not take them out.
    case trashClosed
    /// Moved to another disk, but not all of the original could be removed.
    case restStays
    /// Deleting for good ended halfway.
    case partDeleted
    /// Undo of a move whose original was removed only in part: the copy is the only whole one.
    case partGone
    /// The disk can't exchange two items in one step, or the item is inside of what it shall replace.
    case cannotReplace
    /// A disk is mounted in a folder of it.
    case holdsDisk
    /// What shall be replaced is locked.
    case oldLocked
    /// A file "._name" for a disk that keeps the marks of "name" there.
    case nameOfMarks
    /// The disk has no place for tags or permissions.
    case notKept
    /// The folder that something comes back to.
    case folderGone
    /// A disk was pulled out.
    case diskGone
    /// Another copy of the program is changing files.
    case busy
    /// No archive, or none of a kind that is known.
    case noArchive, damaged
    /// macOS has nothing to unpack it with.
    case unknownPacking
    case password(isWrong: Bool)
    /// An archive without anything in it.
    case nothingInside
    /// Its name would put it outside of the folder everything is taken out to.
    case leadsOut
    /// The same file as another one, which was not taken out.
    case needsOther(String)
    /// So much comes out of it that it can only be meant to fill the disk.
    case endless
    case other(Int32)

    public init(_ number: Int32) {
        switch number {
        case ENOENT, ENOTDIR, ENXIO, ENODEV: self = .notThere
        case EEXIST, ENOTEMPTY: self = .taken
        case EACCES, EPERM: self = .noPermission
        case ENOSPC, EDQUOT: self = .full
        case EROFS: self = .readOnly
        case ENAMETOOLONG: self = .tooLong
        case ECANCELED: self = .stopped
        default: self = .other(number)
        }
    }

    /// Completes "“name” was not copied: …".
    public var reason: String {
        switch self {
        case .notThere: return "it is no longer where it was"
        case .taken: return "the name is taken"
        case .noPermission: return "macOS or your user account doesn't allow it"
        case .full: return "the disk is full"
        case .readOnly: return "the disk can only be read"
        case .locked: return "it is locked"
        case .tooLong: return "the name is too long"
        case .stopped: return "it was stopped"
        case .forbidden: return "it belongs to macOS"
        case .intoItself: return "a folder can't go into itself"
        case .changedMeanwhile: return "it was changed while it was being copied"
        case .changedSince: return "it has changed since"
        case .differs: return "the copy is not the same as the original, which stays where it is"
        case .originalStays: return "it was copied, but the original was changed meanwhile or may not be taken away, so it stays too"
        case .gone: return "what was deleted for good can't come back"
        case .losesMarks: return "the other disk can't keep its tags or other marks; copy it instead"
        case .special(let name): return "“\(name)” is no file that can be copied"
        case .badName: return "this can't be a name"
        case .slash: return "a name can't have “/” in it"
        case .colon: return "the Finder shows “:” as “/”, so it can't be in a new name"
        case .noTrash: return "this disk has no Trash"
        case .trashClosed: return "macOS lets only programs with Full Disk Access take things out of the Trash. You can drag it out in the Finder"
        case .restStays: return "it was moved, but not all of the original could be removed"
        case .partDeleted: return "only a part of it could be deleted. The rest is still there"
        case .partGone: return "a part of the original is gone, so this is the only whole one and stays"
        case .cannotReplace: return "it can't be replaced safely"
        case .holdsDisk: return "another disk is connected inside of it"
        case .oldLocked: return "the one that is there is locked"
        case .nameOfMarks: return "files whose names begin with “._” belong to macOS on this disk, so it can't hold this one"
        case .notKept: return "this disk can't keep that"
        case .folderGone: return "the folder it was in is gone"
        case .diskGone: return "the disk is no longer there"
        case .busy: return "another copy of the program is changing files"
        case .noArchive: return "it is no archive, or of a kind that is not known here"
        case .damaged: return "it is damaged"
        case .unknownPacking: return "macOS has nothing to unpack this kind with"
        case .password(let isWrong): return isWrong ? "the password is not right" : "it is locked with a password"
        case .nothingInside: return "there is nothing in it"
        case .leadsOut: return "it would have ended up outside of its folder, so it was left out"
        case .needsOther(let name): return "it is the same file as “\(name)”, which has to be taken out with it"
        case .endless: return "far more comes out of it than its size allows, as if it were made to fill the disk"
        case .other(let number): return String(cString: strerror(number)).lowercased()
        }
    }
}
