import Darwin

/// Why something could not be done.
public enum Trouble: Error, Equatable, Sendable {
    case notThere, taken, noPermission, full, readOnly, locked, tooLong, stopped
    /// The path belongs to macOS or is a whole disk, so this program never touches it.
    case forbidden
    /// The user's own, but nobody may delete it, as macOS has it for the folders of Home.
    case protected
    /// It is a part of macOS.
    case sealed
    /// The user's own and nothing holds it, but macOS says no.
    case guarded
    /// The folder it is in can't be changed.
    case folderReadOnly
    /// It belongs to another user.
    case notYours
    /// The same, and on the way to another disk, where the copy would belong to this user.
    case notYoursToMoveAway
    /// A folder can't go into itself.
    case intoItself
    /// Someone wrote to it while it was being copied.
    case changedMeanwhile
    /// Something else is where the item or the folder was that the user has agreed to.
    case replacedMeanwhile
    /// The helper with the administrator's rights has ended by itself.
    case rightsAreOver
    /// To put an item of the administrator into the Trash, the Trash itself must be opened.
    case trashNeedsAccess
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
        case .notThere: return "it no longer exists"
        case .taken: return "the name is taken"
        case .noPermission: return "you don't have permission"
        case .full: return "the disk is full"
        case .readOnly: return "the disk is read-only"
        case .locked: return "it is locked"
        case .tooLong: return "the name is too long"
        case .stopped: return "it was stopped"
        case .forbidden: return "it is protected by macOS"
        case .protected: return "macOS protects it from being moved or deleted"
        case .notYoursToMoveAway: return "it belongs to another user, so it can be copied to another disk, but not moved there"
        case .sealed: return "it is a part of macOS"
        case .guarded: return "macOS doesn't allow it"
        case .folderReadOnly: return "the folder it is in is read-only"
        case .notYours: return "it belongs to another user"
        case .intoItself: return "a folder can't go into itself"
        case .changedMeanwhile: return "it was modified while it was being copied"
        case .replacedMeanwhile: return "something else was in its place or at its destination when it was its turn"
        case .rightsAreOver: return "the administrator's permission had ended by then. Try again"
        case .trashNeedsAccess: return "it belongs to the administrator, and only apps with Full Disk Access can move such items to the Trash. Turn it on in System Settings, under Privacy & Security"
        case .changedSince: return "it has been modified since"
        case .differs: return "the copy is not the same as the original, which stays where it is"
        case .originalStays: return "it was copied, but the original was changed meanwhile or may not be taken away, so it stays too"
        case .gone: return "permanently deleted items can't be restored"
        case .losesMarks: return "the other disk can't keep its tags or other marks; copy it instead"
        case .special(let name): return "“\(name)” can't be copied"
        case .badName: return "this name is not allowed"
        case .slash: return "a name can't contain “/”"
        case .colon: return "a name can't contain “:”"
        case .noTrash: return "this disk has no Trash"
        case .trashClosed: return "only apps with Full Disk Access can move items out of the Trash. You can do it in Finder"
        case .restStays: return "it was moved, but not all of the original could be removed"
        case .partDeleted: return "it was only partly deleted"
        case .partGone: return "a part of the original is gone, so this is the only complete one and is kept"
        case .cannotReplace: return "it can't be replaced safely"
        case .holdsDisk: return "another disk is mounted inside it"
        case .oldLocked: return "the existing item is locked"
        case .nameOfMarks: return "files whose names begin with “._” belong to macOS on this disk, so it can't hold this one"
        case .notKept: return "this disk doesn't support it"
        case .folderGone: return "its original folder no longer exists"
        case .diskGone: return "the disk is no longer connected"
        case .busy: return "another copy of the app is changing files"
        case .noArchive: return "it is not an archive, or its format is not supported"
        case .damaged: return "it is damaged"
        case .unknownPacking: return "macOS can't extract this format"
        case .password(let isWrong): return isWrong ? "the password is incorrect" : "it is password-protected"
        case .nothingInside: return "it is empty"
        case .leadsOut: return "it would have ended up outside of its folder, so it was left out"
        case .needsOther(let name): return "it is the same file as “\(name)”, which has to be extracted with it"
        case .endless: return "far more comes out of it than its size allows, as if it were made to fill the disk"
        case .other(let number): return String(cString: strerror(number)).lowercased()
        }
    }
}
