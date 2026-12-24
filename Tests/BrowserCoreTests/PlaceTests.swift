import Foundation
import TestFolders
import Testing
@testable import BrowserCore

@Suite struct AskingPlaceTests {
    /// The places for which macOS asks the user, when a program looks into them for the first time.
    @Test func whereMacOSAsks() {
        func root(_ path: String) -> String? { Places.askedFor(path, home: "/h") }
        #expect(root("/h/Desktop") == "/h/Desktop" && root("/h/Documents/a/b") == "/h/Documents" && root("/h/Downloads") == "/h/Downloads")
        #expect(root("/Volumes/Stick/a") == "/Volumes/Stick" && root("/Volumes") == nil)
        #expect(root("/h/Library/Containers/com.x/Data") == "/h/Library/Containers/com.x" && root("/h/Library/Containers") == nil)
        #expect(root("/h") == nil && root("/h/Projects") == nil && root("/h/Desktops") == nil && root("/") == nil)
    }
}

@Suite struct PathTests {
    @Test func cleaning() {
        #expect(Paths.clean("//a/./b/../c/") == "/a/c")
        #expect(Paths.clean("/..") == "/")
        #expect(Paths.parent("/a/b") == "/a" && Paths.parent("/a") == "/" && Paths.parent("/") == nil)
        #expect(Paths.name("/a/b") == "b" && Paths.name("/") == "/")
        #expect(Paths.join("/", "a") == "/a" && Paths.join("/a", "b") == "/a/b")
        #expect(Paths.isInside("/ab", "/a") == false)
    }
    @Test func homeBothWays() {
        #expect(Paths.expand("~", from: "/x", home: "/h") == "/h")
        #expect(Paths.expand("~/a/", from: "/x", home: "/h") == "/h/a")
        #expect(Paths.expand("../b", from: "/x/y", home: "/h") == "/x/b")
        #expect(Paths.short("/h/a", home: "/h") == "~/a" && Paths.short("/h", home: "/h") == "~" && Paths.short("/hx", home: "/h") == "/hx")
    }
    @Test func crumbs() {
        #expect(Paths.crumbs("/h/a/b", home: "/h").map(\.title) == ["Home", "a", "b"])
        #expect(Paths.crumbs("/h/a/b", home: "/h").map(\.path) == ["/h", "/h/a", "/h/a/b"])
        #expect(Paths.crumbs("/usr/bin", home: "/h").map(\.path) == ["/", "/usr", "/usr/bin"])
        #expect(Paths.crumbs("/h", home: "/h", inFull: true).map(\.title) == ["/", "h"])
        #expect(Paths.crumbs("/", home: "/h").map(\.title) == ["/"])
    }
    @Test func completing() {
        let f = TestFolder()
        for n in ["Projects", "private", "Überblick", ".config"] { f.folder("h/" + n) }
        f.file("h/program.txt")
        let home = f.path + "/h"
        #expect(Paths.completions(of: "~/pr", from: "/", home: home) == ["~/private/", "~/Projects/", "~/program.txt"])
        #expect(Paths.completions(of: "ub", from: home, home: home).map(\.precomposedStringWithCanonicalMapping) == ["Überblick/"])
        #expect(Paths.completions(of: ".c", from: home, home: home) == [".config/"])
        #expect(Paths.completions(of: "~/nothing/x", from: "/", home: home) == [])
        #expect(Paths.completions(of: "", from: home, home: home, limit: 2) == ["private/", "Projects/"])
    }
}

@Suite struct PlacesTests {
    @Test func namesAndPaths() {
        let all = Places.from(["home", "trash", "~/Work", "/opt"], home: "/h")
        #expect(all.map(\.title) == ["Home", "Trash", "Work", "opt"])
        #expect(all.map(\.path) == ["/h", "/h/.Trash", "/h/Work", "/opt"])
    }
    /// It says "iCloud Drive" everywhere, and one step above it is Home.
    @Test func iCloudDrive() {
        let folder = "/h/Library/Mobile Documents/com~apple~CloudDocs"
        #expect(Places.from(["icloud"], home: "/h") == [Place(title: "iCloud Drive", path: folder, symbol: "icloud")])
        #expect(Places.title(folder, home: "/h") == "iCloud Drive" && Places.title("/h", home: "/h") == "Home" && Places.title("/h/a", home: "/h") == "a")
        let crumbs = Paths.crumbs(folder + "/Work", home: "/h", isShort: true)
        #expect(crumbs.map(\.title) == ["Home", "iCloud Drive", "Work"] && crumbs.map(\.path) == ["/h", folder, folder + "/Work"])
        #expect(Paths.crumbs(folder, home: "/h").count == 4 && Paths.crumbs(folder, home: "/h", inFull: true, isShort: true).count == 5)
        #expect(Paths.crumbs("/h/Library/Mobile Documents", home: "/h", isShort: true).map(\.title) == ["Home", "Library", "Mobile Documents"])
    }
    @Test func pinsSurviveEditingByHand() {
        var pins = Pins("# mine\n~/Projects\n/opt/tools | Tools\n")
        #expect(pins.places(home: "/h").map(\.path) == ["/h/Projects", "/opt/tools"])
        #expect(pins.places(home: "/h").map(\.title) == ["Projects", "Tools"])
        pins.toggle("/h/New", home: "/h")
        #expect(pins.text == "# mine\n~/Projects\n/opt/tools | Tools\n~/New\n")
        pins.toggle("/opt/tools", home: "/h")
        #expect(pins.text == "# mine\n~/Projects\n~/New\n")
        var empty = Pins()
        empty.toggle("/x", home: "/h")
        #expect(empty.text == "/x\n")
    }
    @Test func theDiskOfAFolder() {
        let disks = ["/", "/Volumes/A", "/Volumes/AB"].map { Disk(name: $0, path: $0, free: 25, total: 100, canEject: false) }
        #expect(Disk.holding("/Volumes/AB/x", in: disks)?.path == "/Volumes/AB")
        #expect(Disk.holding("/Users", in: disks)?.path == "/")
        #expect(disks[0].used == 0.75)
        #expect(Disk(name: "", path: "/", free: 0, total: 0, canEject: false).used == 0)
        #expect(Disk.all().contains { $0.path == "/" && $0.total > 0 && !$0.canEject })
    }
}

@Suite struct PinsFromWindowsTests {
    @Test func theirLineEndings() { #expect(Pins("~/a\r\n# x\r\n~/b\r\n").places(home: "/h").map(\.path) == ["/h/a", "/h/b"]) }
}

@Suite struct HistoryTests {
    @Test func aFolderThatIsGoneIsForgotten() {
        var h = History("/a")
        for f in ["/gone", "/a", "/b", "/gone", "/b", "/c"] { h.go(to: .init(f)) }
        _ = h.back(); _ = h.back(); _ = h.back()
        #expect(h.current.folder == "/b")
        h.forget("/gone")
        #expect(h.visits.map(\.folder) == ["/a", "/b", "/c"] && h.current.folder == "/b")
    }
    @Test func backReturnsToTheSameItemAndPosition() {
        var h = History("/a")
        h.leave(item: "x", scroll: 40)
        h.go(to: .init("/a/x"))
        #expect(h.canGoBack && !h.canGoForward)
        #expect(h.back() == .init("/a", item: "x", scroll: 40))
        #expect(h.back() == nil)
        #expect(h.forward()?.folder == "/a/x")
        _ = h.back()
        h.go(to: .init("/b"))
        #expect(!h.canGoForward && h.visits.map(\.folder) == ["/a", "/b"])
        h.go(to: .init("/b", item: "y"))
        #expect(h.visits.count == 2 && h.current.item == "y")
    }
    @Test func itDoesNotGrowForever() {
        var h = History("/")
        for i in 0..<500 { h.go(to: .init("/\(i)")) }
        #expect(h.visits.count == 200 && h.current.folder == "/499")
    }
}

@Suite struct WordingTests {
    @Test func sizes() {
        let w = Wording()
        for (n, text) in [(0, "0 bytes"), (1, "1 byte"), (999, "999 bytes"), (1000, "1 KB"), (1540, "1.5 KB"), (4_200_000, "4.2 MB"), (48_400_000, "48 MB"),
                          (999_600, "1 MB"), (999_400, "999 KB"), (2_100_000_000, "2.1 GB"), (9_960_000, "10 MB")] as [(Int64, String)] {
            #expect(w.size(n) == text)
        }
        #expect(Wording(units: .binary).size(1536) == "1.5 KiB" && Wording(units: .binary).size(1023) == "1023 bytes")
        #expect(Wording.count(1, "item") == "1 item" && Wording.count(100_000, "item") == "100,000 items")
    }
    @Test func dates() {
        // Noon today in the time zone of this Mac, whichever it is.
        var t = time_t(1_798_100_000), p = tm()
        localtime_r(&t, &p)
        p.tm_hour = 12; p.tm_min = 0; p.tm_sec = 0
        let now = Int(mktime(&p))
        func at(_ hoursAgo: Int, _ w: Wording = Wording()) -> String { w.date(UInt32(now - hoursAgo * 3600), now: now) }
        #expect(at(3) == "Today 09:00" && at(13) == "Yesterday 23:00" && at(36) == "Yesterday 00:00")
        #expect(at(3, Wording(clock24: false)) == "Today 9:00 am" && at(0, Wording(clock24: false)) == "Today 12:00 pm")
        #expect(at(24 * 10) == "14 Dec" && at(24 * 400) == "19 Nov 2025")
        #expect(at(24 * 10, Wording(dates: .iso)) == "2026-12-14 12:00")
        let r = Wording(dates: .relative)
        #expect(at(0, r) == "just now" && at(1, r) == "1 hour ago" && at(30, r) == "yesterday" && at(72, r) == "3 days ago" && at(24 * 21, r) == "3 weeks ago")
        #expect(at(24 * 90, r) == "3 months ago" && at(24 * 800, r) == "2 years ago")
        #expect(Wording().date(0, now: now) == "–")
        #expect(Wording().exactDate(UInt32(now)) == "24 Dec 2026, 12:00")
    }
}

@Suite struct PinOrderTests {
    @Test func aPinMovesWithItsLineAndAllElseStays() {
        var pins = Pins("# top\n/a | A\n\n# about b\n/b\n# end\n")
        pins.put("/c", before: "/b", home: "/h")
        #expect(pins.text == "# top\n/a | A\n\n# about b\n/c\n/b\n# end\n")
        pins.put("/a", before: nil, home: "/h")
        #expect(pins.text == "# top\n\n# about b\n/c\n/b\n/a | A\n# end\n")
        let before = pins
        pins.put("/a", before: nil, home: "/h")
        pins.put("/b", before: "/b", home: "/h")
        #expect(pins == before)
        var none = Pins("# nothing yet\n\n")
        none.put("/h/x y", before: nil, home: "/h")
        #expect(none.text == "# nothing yet\n~/x y\n")
    }
}
