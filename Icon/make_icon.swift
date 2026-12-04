// Draws the AnyShelf app icon (1024×1024 PNG) on the macOS icon grid (824 pt rounded square).
// Concept: a shelf plank holding the three kinds of things AnyShelf keeps — a document, a photo, a link.
// Usage: swift make_icon.swift <out.png>
import AppKit

let size: CGFloat = 1024
let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "icon_1024.png"
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size), pixelsHigh: Int(size),
                           bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                           colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
let ctx = NSGraphicsContext.current!.cgContext
let space = CGColorSpaceCreateDeviceRGB()

func color(_ hex: UInt32, _ a: CGFloat = 1) -> CGColor {
    CGColor(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: a)
}
func rounded(_ r: CGRect, _ radius: CGFloat) -> CGPath { CGPath(roundedRect: r, cornerWidth: radius, cornerHeight: radius, transform: nil) }

let body = CGRect(x: 100, y: 100, width: 824, height: 824)
let bodyPath = rounded(body, 185)

// Drop shadow + background gradient (deep teal → mint).
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 28, color: color(0x000000, 0.35))
ctx.addPath(bodyPath); ctx.setFillColor(color(0x0F766E)); ctx.fillPath()
ctx.restoreGState()
ctx.saveGState()
ctx.addPath(bodyPath); ctx.clip()
let bg = CGGradient(colorsSpace: space, colors: [color(0x0B5E6B), color(0x0EA5A0), color(0x5EE6B0)] as CFArray,
                    locations: [0, 0.55, 1])!
ctx.drawLinearGradient(bg, start: CGPoint(x: 280, y: 100), end: CGPoint(x: 744, y: 924),
                       options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
let hl = CGGradient(colorsSpace: space, colors: [color(0xFFFFFF, 0.22), color(0xFFFFFF, 0)] as CFArray, locations: [0, 1])!
ctx.drawLinearGradient(hl, start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 560), options: [])

let shadow = color(0x053B3B, 0.35)
func withShadow(_ draw: () -> Void) {
    ctx.saveGState(); ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 20, color: shadow); draw(); ctx.restoreGState()
}

// Shelf plank + two brackets.
let plankY: CGFloat = 420
withShadow {
    ctx.addPath(rounded(CGRect(x: 214, y: plankY, width: 596, height: 46), 23))
    ctx.setFillColor(color(0xFFFFFF)); ctx.fillPath()
}
for bx in [300.0, 724.0] as [CGFloat] {
    ctx.addPath(rounded(CGRect(x: bx - 14, y: plankY - 88, width: 28, height: 96), 14))
    ctx.setFillColor(color(0xFFFFFF, 0.78)); ctx.fillPath()
}

// Document (tall, folded corner).
let doc = CGRect(x: 262, y: plankY + 46, width: 168, height: 226)
withShadow {
    let p = CGMutablePath()
    let fold: CGFloat = 54
    p.move(to: CGPoint(x: doc.minX + 22, y: doc.minY))
    p.addLine(to: CGPoint(x: doc.maxX - 22, y: doc.minY))
    p.addQuadCurve(to: CGPoint(x: doc.maxX, y: doc.minY + 22), control: CGPoint(x: doc.maxX, y: doc.minY))
    p.addLine(to: CGPoint(x: doc.maxX, y: doc.maxY - fold))
    p.addLine(to: CGPoint(x: doc.maxX - fold, y: doc.maxY))
    p.addLine(to: CGPoint(x: doc.minX + 22, y: doc.maxY))
    p.addQuadCurve(to: CGPoint(x: doc.minX, y: doc.maxY - 22), control: CGPoint(x: doc.minX, y: doc.maxY))
    p.addLine(to: CGPoint(x: doc.minX, y: doc.minY + 22))
    p.addQuadCurve(to: CGPoint(x: doc.minX + 22, y: doc.minY), control: CGPoint(x: doc.minX, y: doc.minY))
    ctx.addPath(p); ctx.setFillColor(color(0xFFFFFF)); ctx.fillPath()
}
// Folded corner and text lines.
ctx.move(to: CGPoint(x: doc.maxX - 54, y: doc.maxY)); ctx.addLine(to: CGPoint(x: doc.maxX - 54, y: doc.maxY - 54))
ctx.addLine(to: CGPoint(x: doc.maxX, y: doc.maxY - 54)); ctx.closePath()
ctx.setFillColor(color(0xCFEFEA)); ctx.fillPath()
for (i, w) in ([96, 112, 112, 80] as [CGFloat]).enumerated() {
    ctx.addPath(rounded(CGRect(x: doc.minX + 28, y: doc.maxY - 86 - CGFloat(i) * 34, width: w, height: 14), 7))
    ctx.setFillColor(color(0x0EA5A0, 0.55)); ctx.fillPath()
}

// Photo (square card with a sun and a hill).
let photo = CGRect(x: 456, y: plankY + 46, width: 176, height: 150)
withShadow { ctx.addPath(rounded(photo, 22)); ctx.setFillColor(color(0xFFFFFF)); ctx.fillPath() }
let inner = photo.insetBy(dx: 16, dy: 16)
ctx.saveGState()
ctx.addPath(rounded(inner, 12)); ctx.clip()
let sky = CGGradient(colorsSpace: space, colors: [color(0x7DD3FC), color(0xBAE6FD)] as CFArray, locations: [0, 1])!
ctx.drawLinearGradient(sky, start: CGPoint(x: 0, y: inner.minY), end: CGPoint(x: 0, y: inner.maxY), options: [])
ctx.addEllipse(in: CGRect(x: inner.maxX - 52, y: inner.maxY - 50, width: 34, height: 34))
ctx.setFillColor(color(0xFDE047)); ctx.fillPath()
let hill = CGMutablePath()
hill.move(to: CGPoint(x: inner.minX, y: inner.minY))
hill.addLine(to: CGPoint(x: inner.minX, y: inner.minY + 40))
hill.addQuadCurve(to: CGPoint(x: inner.maxX, y: inner.minY + 30), control: CGPoint(x: inner.midX - 10, y: inner.minY + 110))
hill.addLine(to: CGPoint(x: inner.maxX, y: inner.minY))
ctx.addPath(hill); ctx.setFillColor(color(0x22C55E)); ctx.fillPath()
ctx.restoreGState()

// Link (round badge with a chain symbol).
let badge = CGRect(x: 654, y: plankY + 46, width: 112, height: 112)
withShadow { ctx.addEllipse(in: badge); ctx.setFillColor(color(0xFFFFFF)); ctx.fillPath() }
if let sym = NSImage(systemSymbolName: "link", accessibilityDescription: nil)?
    .withSymbolConfiguration(.init(pointSize: 60, weight: .bold)) {
    let tinted = NSImage(size: sym.size, flipped: false) { r in
        sym.draw(in: r); NSColor(cgColor: color(0x0EA5A0))!.set(); r.fill(using: .sourceAtop); return true
    }
    let s = sym.size
    tinted.draw(in: CGRect(x: badge.midX - s.width / 2, y: badge.midY - s.height / 2, width: s.width, height: s.height))
}
ctx.restoreGState()

ctx.addPath(bodyPath); ctx.setStrokeColor(color(0xFFFFFF, 0.18)); ctx.setLineWidth(3); ctx.strokePath()
NSGraphicsContext.restoreGraphicsState()
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
print("wrote \(out)")
