import AppKit
import Foundation

guard CommandLine.arguments.count == 3 else { exit(64) }
let destination = URL(fileURLWithPath: CommandLine.arguments[1])
let platform = CommandLine.arguments[2]
let size = NSSize(width: 640, height: 390)
guard let bitmap = NSBitmapImageRep(
    bitmapDataPlanes: nil, pixelsWide: Int(size.width), pixelsHigh: Int(size.height),
    bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
    bytesPerRow: 0, bitsPerPixel: 0
), let context = NSGraphicsContext(bitmapImageRep: bitmap) else { exit(1) }
bitmap.size = size
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = context

func color(_ red: CGFloat, _ green: CGFloat, _ blue: CGFloat, _ alpha: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: red, green: green, blue: blue, alpha: alpha)
}

func label(_ text: String, y: CGFloat, size: CGFloat, weight: NSFont.Weight = .regular, ink: NSColor) {
    let style = NSMutableParagraphStyle()
    style.alignment = .center
    NSAttributedString(string: text, attributes: [
        .font: NSFont.systemFont(ofSize: size, weight: weight),
        .foregroundColor: ink,
        .paragraphStyle: style,
    ]).draw(in: NSRect(x: 30, y: y, width: 580, height: size + 8))
}

let canvas = NSRect(origin: .zero, size: size)
color(0.985, 0.973, 0.940).setFill()
NSBezierPath(rect: canvas).fill()
NSGradient(starting: color(0.99, 0.84, 0.68, 0.38), ending: color(0.99, 0.84, 0.68, 0))?
    .draw(fromCenter: NSPoint(x: 320, y: 380), radius: 15,
          toCenter: NSPoint(x: 320, y: 380), radius: 310, options: [.drawsBeforeStartingLocation])

let ink = color(0.16, 0.21, 0.28)
let muted = color(0.29, 0.33, 0.38)
label("読みごよみ", y: 307, size: 29, weight: .semibold, ink: ink)
label("\(platform) · macOS 14+", y: 283, size: 12, ink: muted)

let arrow = NSBezierPath()
arrow.move(to: NSPoint(x: 298, y: 204))
arrow.line(to: NSPoint(x: 342, y: 204))
arrow.move(to: NSPoint(x: 329, y: 217))
arrow.line(to: NSPoint(x: 342, y: 204))
arrow.line(to: NSPoint(x: 329, y: 191))
arrow.lineWidth = 2.75
arrow.lineCapStyle = .round
arrow.lineJoinStyle = .round
color(0.50, 0.27, 0.20).setStroke()
arrow.stroke()

label("拖到「应用程序」以安装", y: 72, size: 15, weight: .medium, ink: ink)
label("Drag to Applications to install", y: 51, size: 12, ink: muted)
NSGraphicsContext.restoreGraphicsState()

guard let data = bitmap.representation(using: .png, properties: [:]) else { exit(1) }
try data.write(to: destination, options: .atomic)
