import AppKit

/// Files that are held over a view, as macOS would tell it, but without a pointer.
@MainActor final class HeldFiles: NSObject, @preconcurrency NSDraggingInfo {
    private let board = NSPasteboard(name: .init("test-\(UUID().uuidString)"))
    var draggingLocation: NSPoint = .zero
    var draggingSourceOperationMask: NSDragOperation

    init(_ paths: [String], _ mask: NSDragOperation = [.copy, .move, .generic, .link]) {
        draggingSourceOperationMask = mask
        board.clearContents()
        board.writeObjects(paths.map { NSURL(fileURLWithPath: $0) })
    }
    func end() { board.releaseGlobally() }
    /// Over this point of the view.
    func over(_ view: NSView, _ x: CGFloat, _ y: CGFloat) -> HeldFiles { draggingLocation = view.convert(NSPoint(x: x, y: y), to: nil); return self }

    var draggingPasteboard: NSPasteboard { board }
    var draggingDestinationWindow: NSWindow? { nil }
    var draggedImageLocation: NSPoint { draggingLocation }
    var draggedImage: NSImage? { nil }
    var draggingSource: Any? { nil }
    var draggingSequenceNumber: Int { 1 }
    var draggingFormation: NSDraggingFormation = .default
    var animatesToDestination = false
    var numberOfValidItemsForDrop = 1
    var springLoadingHighlight: NSSpringLoadingHighlight { .none }
    func slideDraggedImage(to screenPoint: NSPoint) {}
    func enumerateDraggingItems(options: NSDraggingItemEnumerationOptions, for view: NSView?, classes: [AnyClass], searchOptions: [NSPasteboard.ReadingOptionKey: Any],
                                using block: @escaping (NSDraggingItem, Int, UnsafeMutablePointer<ObjCBool>) -> Void) {}
    func resetSpringLoading() {}
}
