import Foundation

/// Addresses of servers whose folders macOS can show as disks.
public enum Server {
    private static let known: Set = ["smb", "cifs", "afp", "nfs", "ftp", "http", "https"]

    /// "nas.local" means smb://nas.local. Nil if it can't be an address.
    public static func address(_ text: String) -> URL? {
        let text = text.trimmingCharacters(in: .whitespaces), whole = text.contains("://") ? text : "smb://" + text
        guard let url = URL(string: whole), let scheme = url.scheme?.lowercased(), known.contains(scheme), let host = url.host, !host.isEmpty else { return nil }
        return url
    }
    /// What may be shown and remembered.
    public static func withoutPassword(_ url: URL) -> String {
        var parts = URLComponents(url: url, resolvingAgainstBaseURL: false)
        parts?.password = nil
        return parts?.string ?? ""
    }
}
