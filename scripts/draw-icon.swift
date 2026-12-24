// Draws the icon of the program: a chest with three drawers, the middle one lit.
//   swift scripts/draw-icon.swift assets/AppIcon.icns
import AppKit

func color(_ hex: UInt32) -> CGColor { CGColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: 1) }
func round(_ r: CGRect, _ radius: CGFloat) -> CGPath { CGPath(roundedRect: r, cornerWidth: radius, cornerHeight: radius, transform: nil) }

/// On a field of 1024 points, 0 at the lower left.
func draw(_ c: CGContext) {
    let body = CGRect(x: 100, y: 100, width: 824, height: 824)
    c.saveGState()
    c.setShadow(offset: CGSize(width: 0, height: -10), blur: 24, color: CGColor(gray: 0, alpha: 0.35))
    c.addPath(round(body, 186)); c.setFillColor(color(0x1F1D24)); c.fillPath()
    c.restoreGState()
    c.saveGState()
    c.addPath(round(body, 186)); c.clip()
    let shade = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: [color(0x322E3A), color(0x1B191F)] as CFArray, locations: [0, 1])!
    c.drawLinearGradient(shade, start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 100), options: [])
    c.restoreGState()
    let width: CGFloat = 520, height: CGFloat = 148, gap: CGFloat = 34
    for i in 0..<3 {
        let isLit = i == 1
        let drawer = CGRect(x: 512 - width / 2, y: 512 - 1.5 * height - gap + CGFloat(i) * (height + gap), width: width, height: height)
        c.addPath(round(drawer, 40)); c.setFillColor(color(isLit ? 0xD8B4A0 : 0x47414F)); c.fillPath()
        let handle = CGRect(x: 512 - 62, y: drawer.midY - 13, width: 124, height: 26)
        c.addPath(round(handle, 13)); c.setFillColor(color(isLit ? 0x2F1C12 : 0x8D8596)); c.fillPath()
    }
}

let out = URL(fileURLWithPath: CommandLine.arguments[1])
let set = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".iconset")
try FileManager.default.createDirectory(at: set, withIntermediateDirectories: true)
for size in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let n = size * scale
        let c = CGContext(data: nil, width: n, height: n, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        c.scaleBy(x: CGFloat(n) / 1024, y: CGFloat(n) / 1024)
        draw(c)
        try NSBitmapImageRep(cgImage: c.makeImage()!).representation(using: .png, properties: [:])!.write(to: set.appendingPathComponent("icon_\(size)x\(size)\(scale == 2 ? "@2x" : "").png"))
    }
}
let tool = Process()
tool.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
tool.arguments = ["-c", "icns", set.path, "-o", out.path]
try tool.run()
tool.waitUntilExit()
try FileManager.default.removeItem(at: set)
exit(tool.terminationStatus)
