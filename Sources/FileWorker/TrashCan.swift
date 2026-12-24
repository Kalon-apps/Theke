import Foundation

/// Where things go instead of being deleted. Returns where the item is now.
public protocol TrashCan: Sendable {
    func put(_ path: String) throws -> String
}

/// The Trash of macOS. Tests never use it.
public struct MacTrash: TrashCan {
    public init() {}
    public func put(_ path: String) throws -> String {
        var place: NSURL?
        do { try FileManager.default.trashItem(at: URL(fileURLWithPath: path, isDirectory: false), resultingItemURL: &place) } catch let error as NSError {
            if error.domain == NSCocoaErrorDomain, error.code == NSFeatureUnsupportedError { throw Trouble.noTrash }
            if let below = error.userInfo[NSUnderlyingErrorKey] as? NSError, below.domain == NSPOSIXErrorDomain { throw Trouble(Int32(below.code)) }
            switch error.code {
            case NSFileNoSuchFileError, NSFileReadNoSuchFileError: throw Trouble.notThere
            case NSFileWriteNoPermissionError, NSFileReadNoPermissionError: throw Trouble.noPermission
            case NSFileWriteVolumeReadOnlyError: throw Trouble.readOnly
            default: throw Trouble.noTrash
            }
        }
        guard let path = place?.path else { throw Trouble.noTrash }
        return path
    }
}
