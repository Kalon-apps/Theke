import CoreGraphics

/// Where a menu stands on the screen, which counts from its lower left corner.
enum MenuPlace {
    /// Below a button or the pointer, in line with its left edge. Where the screen ends it opens to the other side.
    static func below(_ rect: CGRect, _ size: CGSize, in screen: CGRect) -> CGRect {
        let size = CGSize(width: min(size.width, screen.width), height: min(size.height, screen.height))
        let x = rect.minX + size.width <= screen.maxX ? rect.minX : rect.maxX - size.width
        let isBelow = rect.minY - size.height >= screen.minY, isAbove = rect.maxY + size.height <= screen.maxY
        return moved(CGRect(x: x, y: isBelow || !isAbove ? rect.minY - size.height : rect.maxY, width: size.width, height: size.height), into: screen)
    }

    /// At the right of the entry it belongs to, or at its left where there is no room. `padding` is above the first entry of the submenu, so that both stand in one line.
    static func besideEntry(_ entry: CGRect, _ size: CGSize, padding: CGFloat, in screen: CGRect) -> CGRect {
        let size = CGSize(width: min(size.width, screen.width), height: min(size.height, screen.height))
        let x = entry.maxX + size.width <= screen.maxX || entry.minX - size.width < screen.minX ? entry.maxX : entry.minX - size.width
        return moved(CGRect(x: x, y: entry.maxY + padding - size.height, width: size.width, height: size.height), into: screen)
    }

    private static func moved(_ rect: CGRect, into screen: CGRect) -> CGRect {
        CGRect(x: max(screen.minX, min(rect.minX, screen.maxX - rect.width)), y: max(screen.minY, min(rect.minY, screen.maxY - rect.height)), width: rect.width, height: rect.height)
    }

    /// Whether a pointer that came from `start` to `p` goes towards a submenu: it is between the lines from `start` to the two near corners of the submenu.
    static func isBetween(_ p: CGPoint, _ start: CGPoint, and submenu: CGRect) -> Bool {
        let isRight = submenu.midX > start.x, edge = isRight ? submenu.minX : submenu.maxX
        let way = p.x - start.x, all = edge - start.x
        guard isRight ? way > 0 : way < 0, all != 0 else { return false }
        let part = way / all
        return p.y >= start.y + (submenu.minY - start.y) * part && p.y <= start.y + (submenu.maxY - start.y) * part
    }
}
