import Darwin

extension Worker {
    /// macOS lets a program have 256 files open at a time. Every folder on the way down to a deep one takes one. Returns how many there can be now.
    @discardableResult public static func manyFiles() -> Int {
        var limit = rlimit()
        guard getrlimit(RLIMIT_NOFILE, &limit) == 0 else { return 0 }
        if limit.rlim_cur < 8192 {
            limit.rlim_cur = min(8192, limit.rlim_max)
            setrlimit(RLIMIT_NOFILE, &limit)
            getrlimit(RLIMIT_NOFILE, &limit)
        }
        return Int(clamping: limit.rlim_cur)
    }
}
