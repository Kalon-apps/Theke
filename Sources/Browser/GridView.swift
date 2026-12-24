import AppKit
import BrowserCore

/// The items of a folder as pictures with their names below. Like the list it is one view that draws only what is on the screen.
@MainActor final class GridView: RowsView {
    private static let gap: CGFloat = 8
    private static let above: CGFloat = 8
    private static let between: CGFloat = 6

    init(_ look: Look, _ model: FolderModel) { super.init(look, .list, model) }
    required init?(coder: NSCoder) { nil }

    /// Of the pictures, in points.
    var side: CGFloat { look.settings.gridSize }
    private var textLine: CGFloat { (look.settings.fontSize * 1.35).rounded(.up) }
    override var rowHeight: CGFloat { GridView.above + side + GridView.between + 2 * textLine + GridView.above }
    override var margin: CGFloat { RowLayout.inset }
    override var hasArrows: Bool { false }
    private var room: CGFloat { max(0, bounds.width - 2 * margin) }
    override var across: Int { max(1, Int(room / max(side + 32, look.settings.fontSize * 8.5))) }
    override var cellWidth: CGFloat { max(1, (room / CGFloat(across)).rounded(.down)) }

    override func hitRect(_ row: Int) -> CGRect { rect(row).insetBy(dx: GridView.gap / 2, dy: 2) }
    private func pictureBox(_ cell: CGRect) -> CGRect { CGRect(x: (cell.midX - side / 2).rounded(), y: cell.minY + GridView.above, width: side, height: side) }
    /// Icons are a little smaller than pictures, which would otherwise look small beside them.
    private func iconBox(_ box: CGRect) -> CGRect { box.insetBy(dx: (side * 0.07).rounded(), dy: (side * 0.07).rounded()) }
    private func nameTop(_ cell: CGRect) -> CGFloat { cell.minY + GridView.above + side + GridView.between }
    override var iconSizeForMac: CGFloat { side }

    override func draw(_ row: Int, _ p: Painter) {
        let cell = rect(row), entry = model.entry(row), isSelected = model.isSelected(row)
        let lines = look.lines.wrapped(model.name(row), .init(font: .normal, role: isSelected ? .on_selection : .text), width: cell.width - GridView.gap - 8, cutMiddle: look.settings.longNames == .middle)
        // What is selected is as tall as what there is to see.
        var back = hitRect(row)
        back.size.height = nameTop(cell) + CGFloat(lines.count) * textLine + 4 - back.minY
        if isSelected { p.fill(back, .selection, radius: look.radius * 0.8) }
        if model.cursor == row, isActive { p.frame(back, .accent, radius: look.radius * 0.8, width: 1.5) }
        let faded = isFaded(row, entry)
        if faded { p.context.saveGState(); p.context.setAlpha(0.6) }
        let box = pictureBox(cell)
        if let image = thumbnail(row, entry) { drawPicture(image, in: box, p) } else { drawIcon(row, entry, iconBox(box), nil, p) }
        // In the free corner beside the picture, one below the other.
        for (i, color) in dots.of(model.relativePath(row)).enumerated() { p.dot(color, at: CGPoint(x: back.maxX - 8, y: back.minY + 10 + CGFloat(i) * RowsView.dotStep), size: RowsView.dotSize) }
        for (i, line) in lines.enumerated() { p.line(line, .normal, x: cell.midX - line.width / 2, middle: nameTop(cell) + (CGFloat(i) + 0.5) * textLine) }
        if faded { p.context.restoreGState() }
    }

    /// The whole picture, standing on the lower edge of its place, with a fine line around it.
    private func drawPicture(_ image: CGImage, in box: CGRect, _ p: Painter) {
        let scale = min(box.width / CGFloat(image.width), box.height / CGFloat(image.height))
        let size = CGSize(width: (CGFloat(image.width) * scale).rounded(), height: (CGFloat(image.height) * scale).rounded())
        let at = CGRect(x: (box.midX - size.width / 2).rounded(), y: box.maxY - size.height, width: size.width, height: size.height)
        p.image(image, at)
        p.frame(at.insetBy(dx: -0.5, dy: -0.5), .line, radius: 1)
    }

    override func picture(_ row: Int) -> (NSImage, CGRect) {
        let cell = rect(row), box = pictureBox(cell)
        let image = NSImage(size: cell.size, flipped: true) { _ in
            MainActor.assumeIsolated {
                guard let p = Painter(self.look) else { return }
                let at = box.offsetBy(dx: -cell.minX, dy: -cell.minY), entry = self.model.entry(row)
                if let image = self.thumbnail(row, entry) { self.drawPicture(image, in: at, p) } else { self.drawIcon(row, entry, self.iconBox(at), nil, p) }
                let line = self.look.lines.line(self.model.name(row), .init(font: .normal, role: .text), width: cell.width - 12, middle: true)
                let middle = at.maxY + GridView.between + self.textLine / 2
                p.fill(CGRect(x: (cell.width - line.width) / 2 - 6, y: middle - self.textLine / 2, width: line.width + 12, height: self.textLine), .field, radius: 4)
                p.line(line, .normal, x: (cell.width - line.width) / 2, middle: middle)
            }
            return true
        }
        return (image, cell)
    }

    override func nameRect(_ row: Int) -> CGRect {
        let cell = rect(row), height = min(2 * textLine, 2 * ceil(look.settings.fontSize * 0.85))
        return CGRect(x: cell.minX + 2, y: nameTop(cell) + (textLine - height) / 2, width: cell.width - 4, height: height)
    }
}
