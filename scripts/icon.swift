// Renders the 1024px app icon: the launch image (assets/icon-source.png) cropped square,
// set in a macOS squircle with a soft shadow and a faint specular rim.
// Usage: swift scripts/icon.swift <source.png> <out.png>
import AppKit

let args = CommandLine.arguments
let source = NSImage(contentsOfFile: args[1])!
var rect = CGRect(origin: .zero, size: source.size)
let cg = source.cgImage(forProposedRect: &rect, context: nil, hints: nil)!

// Square crop, full width, placed so the rocket sits in the upper third and the flame fills the base.
let side = min(cg.width, cg.height)
let top = min(max(0, Int(Double(cg.height) * 0.343)), cg.height - side)
let square = cg.cropping(to: CGRect(x: (cg.width - side) / 2, y: top, width: side, height: side))!

let size: CGFloat = 1024
let image = NSImage(size: NSSize(width: size, height: size))
image.lockFocus()
let ctx = NSGraphicsContext.current!.cgContext
ctx.interpolationQuality = .high

let inset: CGFloat = 100
let body = CGRect(x: inset, y: inset, width: size - 2 * inset, height: size - 2 * inset)
let squircle = NSBezierPath(roundedRect: body, xRadius: 185, yRadius: 185)

ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -18), blur: 40, color: NSColor(white: 0, alpha: 0.3).cgColor)
NSColor(calibratedRed: 0.04, green: 0.07, blue: 0.3, alpha: 1).setFill()
squircle.fill()
ctx.restoreGState()

ctx.saveGState()
squircle.addClip()
ctx.draw(square, in: body)
ctx.restoreGState()

NSColor(white: 1, alpha: 0.22).setStroke()
squircle.lineWidth = 4
squircle.stroke()
image.unlockFocus()

let rep = NSBitmapImageRep(data: image.tiffRepresentation!)!
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: args[2]))
