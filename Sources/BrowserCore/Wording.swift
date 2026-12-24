import Darwin

/// How sizes and dates are written.
public struct Wording: Equatable, Sendable {
    public enum Dates: String, CaseIterable, Sendable { case friendly, iso, relative }
    public enum Units: String, CaseIterable, Sendable { case decimal, binary }
    public var dates = Dates.friendly
    public var clock24 = true
    public var units = Units.decimal
    public init(dates: Dates = .friendly, clock24: Bool = true, units: Units = .decimal) {
        self.dates = dates
        self.clock24 = clock24
        self.units = units
    }

    /// "4.2 MB". One digit after the point below ten, none above.
    public func size(_ bytes: Int64) -> String {
        let step = units == .decimal ? 1000.0 : 1024.0
        let names = units == .decimal ? ["KB", "MB", "GB", "TB", "PB"] : ["KiB", "MiB", "GiB", "TiB", "PiB"]
        guard Double(bytes) >= step else { return bytes == 1 ? "1 byte" : "\(bytes) bytes" }
        var value = Double(bytes) / step, unit = 0
        // 999.6 KB would be written as "1000 KB".
        while unit < names.count - 1, (value * 10).rounded() / 10 >= step - 0.5 { value /= step; unit += 1 }
        let tenths = (value * 10).rounded()
        let number = tenths < 100 && Int(tenths) % 10 != 0 ? "\(Int(tenths) / 10).\(Int(tenths) % 10)" : "\(Int(value.rounded()))"
        return number + " " + names[unit]
    }

    /// `now` and the time zone are given from outside so that the wording can be tested.
    public func date(_ seconds: UInt32, now: Int) -> String {
        guard seconds > 0 else { return "–" }
        let then = Int(seconds), day = Wording.parts(then), today = Wording.parts(now)
        let time = clock(day)
        switch dates {
        case .iso: return "\(day.year)-\(two(day.month))-\(two(day.day)) \(time)"
        case .friendly:
            let days = today.number - day.number
            if days == 0 { return "Today \(time)" }
            if days == 1 { return "Yesterday \(time)" }
            return calendarDay(day, today: today)
        case .relative:
            let gone = now - then
            if gone < 0 { return calendarDay(day, today: today) }
            if gone < 60 { return "just now" }
            if gone < 3600 { return plural(gone / 60, "minute") }
            if gone < 86400 { return plural(gone / 3600, "hour") }
            let days = today.number - day.number
            if days <= 1 { return "yesterday" }
            if days < 14 { return plural(days, "day") }
            if days < 60 { return plural(days / 7, "week") }
            if days < 730 { return plural(days / 30, "month") }
            return plural(days / 365, "year")
        }
    }

    /// Always the whole date, for the preview.
    public func exactDate(_ seconds: UInt32) -> String {
        guard seconds > 0 else { return "Unknown" }
        let d = Wording.parts(Int(seconds))
        return "\(d.day) \(Wording.months[d.month - 1]) \(d.year), \(clock(d))"
    }

    public static func count(_ n: Int, _ thing: String) -> String { "\(grouped(n)) \(thing)\(n == 1 ? "" : "s")" }

    /// A long name with its middle left out: the beginning and the ending say most.
    public static func brief(_ name: String) -> String { name.count <= 44 ? name : name.prefix(26) + "…" + name.suffix(15) }
    /// 100000 -> "100,000"
    public static func grouped(_ n: Int) -> String {
        var out = "", digits = 0
        for c in String(n).reversed() {
            if digits > 0, digits % 3 == 0, c != "-" { out.append(",") }
            out.append(c)
            digits += 1
        }
        return String(out.reversed())
    }

    private struct Day { let year: Int, month: Int, day: Int, hour: Int, minute: Int, number: Int }
    private static let months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]

    private static func parts(_ seconds: Int) -> Day {
        var t = time_t(seconds), p = tm()
        localtime_r(&t, &p)
        // Days since 1970 in local time, so that "yesterday" means the calendar day.
        let number = Int((Double(seconds + p.tm_gmtoff) / 86400).rounded(.down))
        return Day(year: Int(p.tm_year) + 1900, month: Int(p.tm_mon) + 1, day: Int(p.tm_mday), hour: Int(p.tm_hour), minute: Int(p.tm_min), number: number)
    }

    private func calendarDay(_ day: Day, today: Day) -> String {
        "\(day.day) \(Wording.months[day.month - 1])" + (day.year == today.year ? "" : " \(day.year)")
    }
    private func clock(_ d: Day) -> String {
        clock24 ? "\(two(d.hour)):\(two(d.minute))" : "\((d.hour + 11) % 12 + 1):\(two(d.minute)) \(d.hour < 12 ? "am" : "pm")"
    }
    private func two(_ n: Int) -> String { n < 10 ? "0\(n)" : "\(n)" }
    private func plural(_ n: Int, _ unit: String) -> String { "\(n) \(unit)\(n == 1 ? "" : "s") ago" }
}
