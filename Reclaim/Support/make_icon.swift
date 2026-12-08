// Renders Reclaim's app icon (a cloud holding a storage bar: blue used, green freed) as a 1024 px PNG.
// Usage: swift make_icon.swift <out.png>. build.sh turns it into AppIcon.icns.
import AppKit

let size: CGFloat = 1024
let outPath = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "icon_1024.png"

func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor {
    NSColor(calibratedRed: r / 255, green: g / 255, blue: b / 255, alpha: a).cgColor
}

let img = NSImage(size: NSSize(width: size, height: size))
img.lockFocus()
let ctx = NSGraphicsContext.current!.cgContext

func fill(_ path: CGPath, _ color: CGColor) {
    ctx.addPath(path); ctx.setFillColor(color); ctx.fillPath()
}

// Rounded-square body with a soft drop shadow.
let inset: CGFloat = 100
let body = CGRect(x: inset, y: inset, width: size - inset * 2, height: size - inset * 2)
let shape = CGPath(roundedRect: body, cornerWidth: 185, cornerHeight: 185, transform: nil)
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 30, color: NSColor.black.withAlphaComponent(0.3).cgColor)
fill(shape, NSColor.black.cgColor)
ctx.restoreGState()

ctx.saveGState()
ctx.addPath(shape); ctx.clip()
let sky = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                     colors: [rgb(100, 210, 255), rgb(10, 132, 255)] as CFArray, locations: [0, 1])!
ctx.drawLinearGradient(sky, start: CGPoint(x: 0, y: size), end: CGPoint(x: 0, y: 0), options: [])

// Cloud: overlapping circles on a flat, rounded base.
let cloud = CGMutablePath()
let cx = size / 2, cy = size / 2 + 20, w: CGFloat = 640
let base = CGRect(x: cx - w / 2, y: cy - w * 0.31, width: w, height: w * 0.285)
cloud.addRoundedRect(in: base, cornerWidth: base.height / 2, cornerHeight: base.height / 2)
for (dx, dy, r) in [(-0.25, -0.12, 0.21), (0.02, 0.04, 0.29), (0.27, -0.10, 0.20)] as [(CGFloat, CGFloat, CGFloat)] {
    cloud.addEllipse(in: CGRect(x: cx + dx * w - r * w, y: cy + dy * w - r * w, width: 2 * r * w, height: 2 * r * w))
}
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 24, color: rgb(0, 40, 120, 0.35))
fill(cloud, rgb(255, 255, 255))
ctx.restoreGState()

// Storage bar: blue (used), green (freed), gray (free).
let bar = CGRect(x: size / 2 - 220, y: size / 2 - 92, width: 440, height: 76)
let barShape = CGPath(roundedRect: bar, cornerWidth: 38, cornerHeight: 38, transform: nil)
fill(barShape, rgb(229, 229, 234))
ctx.saveGState()
ctx.addPath(barShape); ctx.clip()
fill(CGPath(rect: CGRect(x: bar.minX, y: bar.minY, width: bar.width * 0.48, height: bar.height), transform: nil), rgb(10, 132, 255))
fill(CGPath(rect: CGRect(x: bar.minX + bar.width * 0.48 + 10, y: bar.minY, width: bar.width * 0.30, height: bar.height), transform: nil), rgb(52, 199, 89))
ctx.restoreGState()

ctx.restoreGState()
img.unlockFocus()
let rep = NSBitmapImageRep(data: img.tiffRepresentation!)!
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: outPath))
