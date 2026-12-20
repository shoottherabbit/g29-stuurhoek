import AppKit
// Gebruik: swift render_icon.swift wheel.svg icon.png
let a = CommandLine.arguments
guard a.count == 3, let svg = NSImage(contentsOf: URL(fileURLWithPath: a[1])) else { print("svg laden mislukt"); exit(1) }
let size = 1024
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
let full = NSRect(x: 0, y: 0, width: size, height: size)
NSColor(calibratedWhite: 0.07, alpha: 1).setFill()
NSBezierPath(roundedRect: full.insetBy(dx: 40, dy: 40), xRadius: 200, yRadius: 200).fill()
svg.draw(in: full.insetBy(dx: 190, dy: 190))
NSGraphicsContext.restoreGraphicsState()
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: a[2]))
