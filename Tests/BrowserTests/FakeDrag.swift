import AppKit

/// A drag as macOS tells a view of it, without one on the screen.
@MainActor final class FakeDrag: NSObject, @preconcurrency NSDraggingInfo {
    let board = NSPasteboard.withUniqueName()
    var draggingLocation = NSPoint.zero
    var draggingSourceOperationMask: NSDragOperation = [.copy, .move, .generic]

    init(_ paths: [String]) {
        super.init()
        board.clearContents()
        board.writeObjects(paths.map { NSURL(fileURLWithPath: $0, isDirectory: false) })
    }
    /// Over this point of a view.
    func at(_ point: NSPoint, in view: NSView) -> FakeDrag {
        draggingLocation = view.convert(point, to: nil)
        return self
    }

    var draggingDestinationWindow: NSWindow? { nil }
    var draggedImageLocation: NSPoint { .zero }
    var draggedImage: NSImage? { nil }
    var draggingPasteboard: NSPasteboard { board }
    var draggingSource: Any? { nil }
    var draggingSequenceNumber: Int { 1 }
    var draggingFormation: NSDraggingFormation = .default
    var animatesToDestination = false
    var numberOfValidItemsForDrop = 0
    var springLoadingHighlight: NSSpringLoadingHighlight { .none }
    func slideDraggedImage(to screenPoint: NSPoint) {}
    func enumerateDraggingItems(options: NSDraggingItemEnumerationOptions, for view: NSView?, classes: [AnyClass], searchOptions: [NSPasteboard.ReadingOptionKey: Any],
                                using block: @escaping (NSDraggingItem, Int, UnsafeMutablePointer<ObjCBool>) -> Void) {}
    func resetSpringLoading() {}
    deinit { board.releaseGlobally() }
}
