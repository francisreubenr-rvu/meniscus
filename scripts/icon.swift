// Renders the 1024px app icon: a pale water-glass squircle holding a single drop.
import AppKit

let size: CGFloat = 1024
let image = NSImage(size: NSSize(width: size, height: size))
image.lockFocus()
let ctx = NSGraphicsContext.current!.cgContext

let inset: CGFloat = 100
let body = CGRect(x: inset, y: inset, width: size - 2 * inset, height: size - 2 * inset)
let squircle = NSBezierPath(roundedRect: body, xRadius: 185, yRadius: 185)

// Soft drop shadow under the tile.
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -18), blur: 40, color: NSColor(white: 0, alpha: 0.28).cgColor)
NSColor(calibratedRed: 0.93, green: 0.96, blue: 0.97, alpha: 1).setFill()
squircle.fill()
ctx.restoreGState()

// Cool water body: deep at the bottom, near-white at the top.
squircle.addClip()
NSGradient(colors: [
    NSColor(calibratedRed: 0.16, green: 0.36, blue: 0.47, alpha: 1),
    NSColor(calibratedRed: 0.45, green: 0.74, blue: 0.84, alpha: 1),
    NSColor(calibratedRed: 0.90, green: 0.96, blue: 0.97, alpha: 1),
])!.draw(in: body, angle: 90)

// Meniscus: the curved waterline across the tile.
let wave = NSBezierPath()
wave.move(to: CGPoint(x: body.minX, y: 560))
wave.curve(to: CGPoint(x: body.maxX, y: 560),
           controlPoint1: CGPoint(x: 380, y: 610), controlPoint2: CGPoint(x: 640, y: 505))
wave.line(to: CGPoint(x: body.maxX, y: body.maxY))
wave.line(to: CGPoint(x: body.minX, y: body.maxY))
wave.close()
NSColor(white: 1, alpha: 0.32).setFill()
wave.fill()

// The drop.
let drop = NSBezierPath()
drop.move(to: CGPoint(x: 512, y: 780))
drop.curve(to: CGPoint(x: 512, y: 300), controlPoint1: CGPoint(x: 512, y: 700), controlPoint2: CGPoint(x: 330, y: 300))
drop.curve(to: CGPoint(x: 512, y: 780), controlPoint1: CGPoint(x: 694, y: 300), controlPoint2: CGPoint(x: 512, y: 700))
NSColor(white: 1, alpha: 0.92).setFill()
drop.fill()
NSColor(calibratedRed: 0.58, green: 0.87, blue: 0.95, alpha: 1).setStroke()
drop.lineWidth = 6
drop.stroke()

// Specular rim.
NSColor(white: 1, alpha: 0.55).setStroke()
squircle.lineWidth = 6
squircle.stroke()
image.unlockFocus()

let rep = NSBitmapImageRep(data: image.tiffRepresentation!)!
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
