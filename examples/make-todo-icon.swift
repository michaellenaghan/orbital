// Generates the todo demo's placeholder app icon: writes a 1024x1024 PNG to
// the given path, ready for make-icns.sh.
//
//   swift examples/make-todo-icon.swift /tmp/icon.png
//   orbital/make-icns.sh /tmp/icon.png examples/todo/AppIcon.icns
//
// A full-bleed rounded rect with a checkmark, in the modern macOS icon style
// (the squircle inset is drawn here; the system does not mask plain .icns).
//
// Lives in examples/, not examples/todo/, on purpose: make-app.sh copies
// everything in the app dir except Info.plist into the bundle, so this
// source must stay outside todo/ to avoid shipping inside Todo.app.
import AppKit

guard CommandLine.arguments.count == 2 else {
    FileHandle.standardError.write(Data("usage: swift make-todo-icon.swift <output.png>\n".utf8))
    exit(64)
}

let size: CGFloat = 1024
let image = NSImage(size: NSSize(width: size, height: size))
image.lockFocus()

// macOS icon grid: artwork inset ~10% from the canvas edge.
let inset = size * 0.1
let rect = NSRect(x: inset, y: inset, width: size - 2 * inset, height: size - 2 * inset)
let squircle = NSBezierPath(roundedRect: rect, xRadius: size * 0.18, yRadius: size * 0.18)

NSGradient(
    starting: NSColor(calibratedRed: 0.20, green: 0.55, blue: 0.95, alpha: 1),
    ending: NSColor(calibratedRed: 0.10, green: 0.30, blue: 0.70, alpha: 1)
)!.draw(in: squircle, angle: -90)

let check = NSBezierPath()
check.lineWidth = size * 0.07
check.lineCapStyle = .round
check.lineJoinStyle = .round
check.move(to: NSPoint(x: size * 0.32, y: size * 0.52))
check.line(to: NSPoint(x: size * 0.45, y: size * 0.37))
check.line(to: NSPoint(x: size * 0.70, y: size * 0.65))
NSColor.white.setStroke()
check.stroke()

image.unlockFocus()

let tiff = image.tiffRepresentation!
let png = NSBitmapImageRep(data: tiff)!.representation(using: .png, properties: [:])!
try! png.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
