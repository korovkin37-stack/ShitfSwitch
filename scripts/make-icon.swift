// Generates the app icon: Resources/AppIcon.icns and the 512 px Resources/AppIcon.png for the README.
// Run from anywhere with `swift scripts/make-icon.swift`.
import AppKit
import CoreText

let projectRoot = URL(fileURLWithPath: #filePath)          // …/scripts/make-icon.swift
    .deletingLastPathComponent().deletingLastPathComponent()
let resources = projectRoot.appendingPathComponent("Resources", isDirectory: true)
let iconset = resources.appendingPathComponent("AppIcon.iconset", isDirectory: true)

/// Draws the icon into `pixels × pixels`. Everything below is laid out on a 1024-unit canvas.
func draw(in context: CGContext, pixels: Int) {
    let simple = pixels <= 64          // ⇧⌘ turns to mush this small; ⌘ alone stays readable
    context.scaleBy(x: CGFloat(pixels) / 1024, y: CGFloat(pixels) / 1024)

    // The plate: a rounded square in Apple's icon proportions, with the usual soft shadow.
    let plate = CGRect(x: 112, y: 112, width: 800, height: 800)
    let radius = plate.width * 0.2237
    let shape = CGPath(roundedRect: plate, cornerWidth: radius, cornerHeight: radius, transform: nil)

    context.saveGState()
    context.setShadow(offset: CGSize(width: 0, height: -14), blur: 30, color: CGColor(red: 0, green: 0, blue: 0, alpha: 0.35))
    context.addPath(shape)
    context.setFillColor(CGColor(red: 0.09, green: 0.1, blue: 0.13, alpha: 1))
    context.fillPath()
    context.restoreGState()

    context.saveGState()
    context.addPath(shape)
    context.clip()
    let colors = [CGColor(red: 0.3, green: 0.34, blue: 0.42, alpha: 1), CGColor(red: 0.08, green: 0.09, blue: 0.12, alpha: 1)] as CFArray
    let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!, colors: colors, locations: [0, 1])!
    context.drawLinearGradient(gradient, start: CGPoint(x: 512, y: plate.maxY), end: CGPoint(x: 512, y: plate.minY), options: [])
    context.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.12))
    context.setLineWidth(3)
    context.addPath(shape)
    context.strokePath()
    context.restoreGState()

    // The shortcut itself, in the symbols macOS uses.
    let font = NSFont.systemFont(ofSize: simple ? 540 : 420, weight: .medium)
    let attributes: [NSAttributedString.Key: Any] = [
        kCTFontAttributeName as NSAttributedString.Key: font,
        kCTForegroundColorAttributeName as NSAttributedString.Key: CGColor(red: 1, green: 1, blue: 1, alpha: 1),
    ]
    let line = CTLineCreateWithAttributedString(NSAttributedString(string: simple ? "⌘" : "⇧⌘", attributes: attributes))
    var ascent: CGFloat = 0
    var descent: CGFloat = 0
    let width = CTLineGetTypographicBounds(line, &ascent, &descent, nil)
    context.textPosition = CGPoint(x: (1024 - width) / 2, y: (1024 - ascent - descent) / 2 + descent)
    CTLineDraw(line, context)
}

func makeImage(pixels: Int) -> CGImage {
    let context = CGContext(
        data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB)!,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!
    draw(in: context, pixels: pixels)
    return context.makeImage()!
}

func writePNG(_ image: CGImage, to url: URL) throws {
    let data = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])!
    try data.write(to: url)
}

try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
for points in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let pixels = points * scale
        let name = scale == 1 ? "icon_\(points)x\(points).png" : "icon_\(points)x\(points)@2x.png"
        try writePNG(makeImage(pixels: pixels), to: iconset.appendingPathComponent(name))
    }
}
try writePNG(makeImage(pixels: 512), to: resources.appendingPathComponent("AppIcon.png"))

let iconutil = Process()
iconutil.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
iconutil.arguments = ["-c", "icns", iconset.path, "-o", resources.appendingPathComponent("AppIcon.icns").path]
try iconutil.run()
iconutil.waitUntilExit()
guard iconutil.terminationStatus == 0 else {
    // The iconset stays behind for inspection; .gitignore keeps it out of the repository.
    print("iconutil failed with status \(iconutil.terminationStatus); the iconset is left in \(iconset.path)")
    exit(1)
}
try FileManager.default.removeItem(at: iconset)
print("Wrote \(resources.path)/AppIcon.icns and AppIcon.png")
