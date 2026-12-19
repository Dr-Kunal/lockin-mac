// Draws the app icon. Usage: swift Resources/icon.swift <out.png>
import AppKit

let s: CGFloat = 1024
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 1024, pixelsHigh: 1024, bitsPerSample: 8, samplesPerPixel: 4,
                           hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
let c = NSGraphicsContext.current!.cgContext
func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor { CGColor(srgbRed: r, green: g, blue: b, alpha: a) }
let mid = CGPoint(x: s / 2, y: s / 2), space = CGColorSpace(name: CGColorSpace.sRGB)!

// Apple's grid: an 824 pt tile with a soft shadow.
let tile = CGPath(roundedRect: CGRect(x: 100, y: 100, width: 824, height: 824), cornerWidth: 186, cornerHeight: 186, transform: nil)
c.saveGState()
c.setShadow(offset: CGSize(width: 0, height: -10), blur: 24, color: rgb(0, 0, 0, 0.35))
c.addPath(tile); c.setFillColor(rgb(0.07, 0.09, 0.11)); c.fillPath()
c.restoreGState()
c.saveGState()
c.addPath(tile); c.clip()
c.drawLinearGradient(CGGradient(colorsSpace: space, colors: [rgb(0.17, 0.20, 0.23), rgb(0.05, 0.07, 0.09)] as CFArray, locations: [0, 1])!,
                     start: CGPoint(x: 0, y: 924), end: CGPoint(x: 0, y: 100), options: [])
c.drawRadialGradient(CGGradient(colorsSpace: space, colors: [rgb(1, 0.62, 0.38, 0.28), rgb(1, 0.62, 0.38, 0)] as CFArray, locations: [0, 1])!,
                     startCenter: mid, startRadius: 0, endCenter: mid, endRadius: 400, options: [])
c.restoreGState()

// The dial, three quarters lit. Few thick ticks, so it still reads at 16 px.
let ticks = 24
c.setLineCap(.round); c.setLineWidth(30)
for i in 0..<ticks {
    let a = CGFloat.pi / 2 - CGFloat(i) / CGFloat(ticks) * 2 * .pi
    c.setStrokeColor(i < ticks * 3 / 4 ? rgb(1, 0.62, 0.38) : rgb(1, 1, 1, 0.17))
    c.move(to: CGPoint(x: mid.x + cos(a) * 252, y: mid.y + sin(a) * 252))
    c.addLine(to: CGPoint(x: mid.x + cos(a) * 316, y: mid.y + sin(a) * 316))
    c.strokePath()
}

// The keyhole.
c.setFillColor(rgb(0.95, 0.94, 0.91))
c.fillEllipse(in: CGRect(x: mid.x - 82, y: mid.y - 22, width: 164, height: 164))
let slot = CGMutablePath()
slot.addLines(between: [CGPoint(x: mid.x - 34, y: mid.y + 20), CGPoint(x: mid.x + 34, y: mid.y + 20), CGPoint(x: mid.x + 74, y: mid.y - 138), CGPoint(x: mid.x - 74, y: mid.y - 138)])
slot.closeSubpath()
c.setLineJoin(.round); c.setLineWidth(16); c.setStrokeColor(rgb(0.95, 0.94, 0.91))
c.addPath(slot); c.drawPath(using: .fillStroke)

try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
