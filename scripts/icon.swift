// Draws Notewake's icon: a pen stroke leaving a widening wake. swift scripts/icon.swift out.iconset
import AppKit
let dir = CommandLine.arguments[1]; try! FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
func draw(_ px: Int) -> Data {
    let r = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: r)
    let s = CGFloat(px) / 1024, c = NSGraphicsContext.current!.cgContext; c.scaleBy(x: s, y: s)
    func rgb(_ v: UInt32) -> NSColor { NSColor(srgbRed: CGFloat(v >> 16 & 255) / 255, green: CGFloat(v >> 8 & 255) / 255, blue: CGFloat(v & 255) / 255, alpha: 1) }
    let tile = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 186, yRadius: 186)
    NSGradient(starting: rgb(0x123F5E), ending: rgb(0x2A7FB0))!.draw(in: tile, angle: 90)
    tile.addClip()
    let tip = NSPoint(x: 512, y: 742)
    for (i, w) in [CGFloat(110), 220, 330].enumerated() {
        for side in [CGFloat(-1), 1] {
            let p = NSBezierPath(); p.lineWidth = 44; p.lineCapStyle = .round
            p.move(to: NSPoint(x: tip.x + side * (w * 0.42), y: tip.y - 130 - CGFloat(i) * 50)); p.curve(to: NSPoint(x: tip.x + side * w, y: 270), controlPoint1: NSPoint(x: tip.x + side * w * 0.6, y: 500), controlPoint2: NSPoint(x: tip.x + side * w * 0.8, y: 380))
            NSColor.white.withAlphaComponent([0.95, 0.6, 0.3][i]).setStroke(); p.stroke()
        }
    }
    rgb(0xFF7A45).setFill(); NSBezierPath(ovalIn: NSRect(x: tip.x - 62, y: tip.y - 62, width: 124, height: 124)).fill()
    NSGraphicsContext.restoreGraphicsState(); return r.representation(using: .png, properties: [:])!
}
for n in [16, 32, 128, 256, 512] { try! draw(n).write(to: URL(fileURLWithPath: "\(dir)/icon_\(n)x\(n).png")); try! draw(n * 2).write(to: URL(fileURLWithPath: "\(dir)/icon_\(n)x\(n)@2x.png")) }
