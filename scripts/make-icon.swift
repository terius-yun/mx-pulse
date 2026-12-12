// Draws the app icon and writes Resources/AppIcon.icns: `swift scripts/make-icon.swift`.
// Give a path as the argument to also get a 256-pixel PNG there, for a look at it.
// One pulse on a dark plate: the same idea as the menu bar's waveform.
import AppKit

let plateTop = 0x3A3F8F, plateBottom = 0x1E2152, stroke = 0xFFFFFF

func color(_ hex: Int) -> CGColor {
    CGColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
}

/// The pulse, in a box 100 wide and 100 high with y counted downward.
let pulse: [(CGFloat, CGFloat)] = [(8, 50), (30, 50), (38, 30), (48, 78), (58, 14), (68, 66), (74, 50), (92, 50)]

func png(size: Int) -> Data {
    let s = CGFloat(size)
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                        space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    // The plate: macOS icons leave about a tenth of the canvas empty on every side.
    let plate = CGRect(x: 0, y: 0, width: s, height: s).insetBy(dx: s * 0.098, dy: s * 0.098)
    let shape = CGPath(roundedRect: plate, cornerWidth: plate.width * 0.225, cornerHeight: plate.width * 0.225, transform: nil)
    ctx.setShadow(offset: CGSize(width: 0, height: -s * 0.01), blur: s * 0.025, color: CGColor(gray: 0, alpha: 0.3))
    ctx.addPath(shape); ctx.setFillColor(color(plateBottom)); ctx.fillPath()
    ctx.setShadow(offset: .zero, blur: 0, color: nil)
    ctx.saveGState()
    ctx.addPath(shape); ctx.clip()
    let gradient = CGGradient(colorsSpace: space, colors: [color(plateTop), color(plateBottom)] as CFArray, locations: [0, 1])!
    ctx.drawLinearGradient(gradient, start: CGPoint(x: 0, y: plate.maxY), end: CGPoint(x: 0, y: plate.minY), options: [])
    ctx.restoreGState()

    let box = plate.insetBy(dx: plate.width * 0.12, dy: plate.width * 0.12)
    // Core Graphics counts upward, so y is flipped.
    let points = pulse.map { CGPoint(x: box.minX + $0.0 / 100 * box.width, y: box.maxY - $0.1 / 100 * box.height) }
    ctx.addLines(between: points)
    ctx.setStrokeColor(color(stroke))
    ctx.setLineWidth(max(1.5, plate.width * 0.06))
    ctx.setLineCap(.round); ctx.setLineJoin(.round)
    ctx.strokePath()
    return NSBitmapImageRep(cgImage: ctx.makeImage()!).representation(using: .png, properties: [:])!
}

let set = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("AppIcon-\(ProcessInfo.processInfo.processIdentifier).iconset")
try FileManager.default.createDirectory(at: set, withIntermediateDirectories: true)
for points in [16, 32, 128, 256, 512] {
    try png(size: points).write(to: set.appendingPathComponent("icon_\(points)x\(points).png"))
    try png(size: points * 2).write(to: set.appendingPathComponent("icon_\(points)x\(points)@2x.png"))
}
let tool = Process()
tool.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
tool.arguments = ["-c", "icns", set.path, "-o", "Resources/AppIcon.icns"]
try tool.run(); tool.waitUntilExit()
if let preview = CommandLine.arguments.dropFirst().first {
    try? FileManager.default.removeItem(atPath: preview)
    try FileManager.default.copyItem(at: set.appendingPathComponent("icon_256x256.png"), to: URL(fileURLWithPath: preview))
}
try FileManager.default.removeItem(at: set)
exit(tool.terminationStatus)
