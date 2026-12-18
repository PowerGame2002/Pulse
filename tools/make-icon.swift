// Draws the Pulse app icon and writes an .iconset folder.
// Usage: swift tools/make-icon.swift <output.iconset>
import AppKit

let output = URL(fileURLWithPath: CommandLine.arguments.dropFirst().first ?? "Pulse.iconset")
try? FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)

func drawIcon(size: CGFloat) -> NSImage {
    let image = NSImage(size: NSSize(width: size, height: size))
    image.lockFocus()
    guard let context = NSGraphicsContext.current?.cgContext else { fatalError("no context") }

    // macOS icon grid: the shape fills ~80 % of the canvas.
    let inset = size * 0.1
    let rect = CGRect(x: inset, y: inset, width: size - inset * 2, height: size - inset * 2)
    let radius = rect.width * 0.225
    let shape = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)

    // Drop shadow.
    context.saveGState()
    context.setShadow(offset: CGSize(width: 0, height: -size * 0.012), blur: size * 0.03,
                      color: NSColor.black.withAlphaComponent(0.35).cgColor)
    context.addPath(shape)
    context.setFillColor(NSColor.black.cgColor)
    context.fillPath()
    context.restoreGState()

    // Background gradient: deep navy to indigo.
    context.saveGState()
    context.addPath(shape)
    context.clip()
    let colors = [NSColor(red: 0.07, green: 0.09, blue: 0.20, alpha: 1).cgColor,
                  NSColor(red: 0.16, green: 0.12, blue: 0.42, alpha: 1).cgColor] as CFArray
    let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1])!
    context.drawLinearGradient(gradient, start: CGPoint(x: rect.minX, y: rect.minY),
                               end: CGPoint(x: rect.maxX, y: rect.maxY), options: [])

    // Faint grid lines, like a monitor screen.
    context.setStrokeColor(NSColor.white.withAlphaComponent(0.06).cgColor)
    context.setLineWidth(max(1, size * 0.004))
    for step in 1..<6 {
        let y = rect.minY + rect.height * CGFloat(step) / 6
        context.move(to: CGPoint(x: rect.minX, y: y))
        context.addLine(to: CGPoint(x: rect.maxX, y: y))
    }
    context.strokePath()

    // The pulse line.
    let w = rect.width
    let h = rect.height
    let base = rect.minY + h * 0.47
    let points: [CGPoint] = [
        CGPoint(x: rect.minX + w * 0.08, y: base),
        CGPoint(x: rect.minX + w * 0.32, y: base),
        CGPoint(x: rect.minX + w * 0.40, y: base + h * 0.12),
        CGPoint(x: rect.minX + w * 0.49, y: base - h * 0.26),
        CGPoint(x: rect.minX + w * 0.58, y: base + h * 0.33),
        CGPoint(x: rect.minX + w * 0.66, y: base),
        CGPoint(x: rect.minX + w * 0.92, y: base),
    ]
    let line = CGMutablePath()
    line.addLines(between: points)

    let lineColors = [NSColor(red: 0.20, green: 0.85, blue: 0.95, alpha: 1).cgColor,
                      NSColor(red: 0.45, green: 1.00, blue: 0.60, alpha: 1).cgColor,
                      NSColor(red: 1.00, green: 0.45, blue: 0.40, alpha: 1).cgColor] as CFArray
    let lineGradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: lineColors,
                                  locations: [0, 0.5, 1])!

    for (width, alpha) in [(0.075, 0.18), (0.035, 1.0)] {
        context.saveGState()
        context.addPath(line)
        context.setLineWidth(w * CGFloat(width))
        context.setLineCap(.round)
        context.setLineJoin(.round)
        context.replacePathWithStrokedPath()
        context.clip()
        context.setAlpha(CGFloat(alpha))
        context.drawLinearGradient(lineGradient, start: CGPoint(x: rect.minX, y: base),
                                   end: CGPoint(x: rect.maxX, y: base), options: [])
        context.restoreGState()
    }

    // Glossy top highlight.
    let highlight = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                               colors: [NSColor.white.withAlphaComponent(0.12).cgColor,
                                        NSColor.white.withAlphaComponent(0).cgColor] as CFArray,
                               locations: [0, 1])!
    context.drawLinearGradient(highlight, start: CGPoint(x: rect.midX, y: rect.maxY),
                               end: CGPoint(x: rect.midX, y: rect.midY), options: [])
    context.restoreGState()

    image.unlockFocus()
    return image
}

let sizes: [(String, CGFloat)] = [
    ("icon_16x16", 16), ("icon_16x16@2x", 32), ("icon_32x32", 32), ("icon_32x32@2x", 64),
    ("icon_128x128", 128), ("icon_128x128@2x", 256), ("icon_256x256", 256), ("icon_256x256@2x", 512),
    ("icon_512x512", 512), ("icon_512x512@2x", 1024),
]
for (name, size) in sizes {
    let image = drawIcon(size: size)
    guard let tiff = image.tiffRepresentation, let bitmap = NSBitmapImageRep(data: tiff),
          let png = bitmap.representation(using: .png, properties: [:]) else { fatalError("encode failed") }
    try png.write(to: output.appendingPathComponent("\(name).png"))
}
print("Wrote \(output.path)")
