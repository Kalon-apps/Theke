import AppKit
import BrowserCore
@preconcurrency import QuickLookThumbnailing

/// Small pictures of files for one view. They are asked for only when the view has rested for a moment,
/// only for what is on the screen then, and no more than `limit` bytes of them are kept.
@MainActor final class Thumbnails {
    struct Want: Hashable {
        let path: String
        let modified: UInt32
        let size: Int64
        /// Of the longer side, in points.
        let side: CGFloat
    }
    /// Makes one picture and calls back on any thread; returns what stops it.
    typealias Maker = @Sendable (Want, @escaping @Sendable (CGImage?) -> Void) -> (@Sendable () -> Void)

    /// What is on the screen and has a picture, with the item's row.
    var onScreen: () -> [(row: Int, want: Want)] = { [] }
    var arrived: (Int) -> Void = { _ in }
    var make: Maker = Thumbnails.quickLook
    var limit = 32 * 1024 * 1024
    /// How long the view must be still.
    var rest = 0.1
    private static let atOnce = 4

    private struct Kept { let image: CGImage?; let bytes: Int; var used: Int }
    private var kept: [Want: Kept] = [:]
    private(set) var bytes = 0
    private var use = 0
    private var running: [Want: (number: Int, stop: @Sendable () -> Void)] = [:]
    private var queue: [(row: Int, want: Want)] = []
    private var number = 0
    private var movedAt = DispatchTime.now()
    private var isWaiting = false

    /// nil while there is none, and for good if the file has none.
    func image(_ want: Want) -> CGImage? {
        guard let found = kept[want] else { return nil }
        use += 1
        kept[want]!.used = use
        return found.image
    }
    func knows(_ want: Want) -> Bool { kept[want] != nil }

    /// The view shows something else than a moment ago.
    func moved() {
        movedAt = .now()
        queue = []
        guard !isWaiting else { return }
        isWaiting = true
        Work.begin()
        wait(rest)
    }

    private func wait(_ time: Double) {
        DispatchQueue.main.asyncAfter(deadline: .now() + time) { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return Work.end() }
                let left = self.rest - seconds(since: self.movedAt)
                if left > 0.005 { return self.wait(left) }
                self.isWaiting = false
                Work.end()
                self.load()
            }
        }
    }

    private func load() {
        let seen = onScreen()
        let wanted = Set(seen.map(\.want))
        for (want, job) in running where !wanted.contains(want) { stop(want, job.stop) }
        queue = seen.filter { !knows($0.want) && running[$0.want] == nil }.reversed()
        next()
    }

    private func next() {
        while running.count < Thumbnails.atOnce, let (row, want) = queue.popLast() {
            number += 1
            let mine = number
            Work.begin()
            let stop = make(want) { [weak self] image in
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        // What was stopped has been counted already.
                        guard let self, self.running[want]?.number == mine else { return }
                        self.running[want] = nil
                        Work.end()
                        self.keep(image, for: want)
                        if image != nil { self.arrived(row) }
                        self.next()
                    }
                }
            }
            running[want] = (mine, stop)
        }
    }

    private func stop(_ want: Want, _ stop: @Sendable () -> Void) {
        running[want] = nil
        stop()
        Work.end()
    }

    private func keep(_ image: CGImage?, for want: Want) {
        use += 1
        let size = image.map { $0.bytesPerRow * $0.height } ?? 0
        kept[want] = Kept(image: image, bytes: size, used: use)
        bytes += size
        guard bytes > limit else { return }
        // The longest unused go first, and nothing that is in view, which would only be asked for again.
        let seen = Set(onScreen().map(\.want))
        for (old, value) in kept.filter({ $0.value.bytes > 0 && !seen.contains($0.key) }).sorted(by: { $0.value.used < $1.value.used }) {
            guard bytes > limit else { break }
            kept[old] = nil
            bytes -= value.bytes
        }
    }

    /// Everything under way stops and all pictures are let go.
    func close() {
        for (want, job) in running { stop(want, job.stop) }
        queue = []
        kept = [:]
        bytes = 0
    }

    nonisolated static let quickLook: Maker = { want, done in
        let request = QLThumbnailGenerator.Request(fileAt: URL(fileURLWithPath: want.path, isDirectory: false), size: CGSize(width: want.side, height: want.side), scale: 2, representationTypes: .thumbnail)
        let stop = StopSign()
        DispatchQueue.global(qos: .utility).async {
            Fence.check(want.path)
            guard !stop.isUp else { return }
            QLThumbnailGenerator.shared.generateBestRepresentation(for: request) { picture, _ in done(picture?.cgImage) }
        }
        return { stop.raise(); QLThumbnailGenerator.shared.cancel(request) }
    }
}

extension CGImage {
    /// The largest place of the picture's shape in the middle of `box`.
    func fitted(in box: CGRect) -> CGRect {
        let scale = min(box.width / CGFloat(width), box.height / CGFloat(height))
        let size = CGSize(width: CGFloat(width) * scale, height: CGFloat(height) * scale)
        return CGRect(x: box.midX - size.width / 2, y: box.midY - size.height / 2, width: size.width, height: size.height)
    }
}

extension Kind {
    /// Files that have a picture of their own worth showing.
    var hasPicture: Bool { [.picture, .film, .pdf].contains(family) }
}
