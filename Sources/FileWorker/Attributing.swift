import Foundation

/// Tags, permissions and the lock of files.
extension Worker {
    func set(_ attributes: Attributes, _ paths: [String], _ outcome: inout Outcome) throws { throw Trouble.other(ENOTSUP) }
}
