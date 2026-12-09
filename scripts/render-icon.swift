import AppKit
import CoreGraphics
import UniformTypeIdentifiers

let destination = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)

let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
func color(_ red: CGFloat, _ green: CGFloat, _ blue: CGFloat, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: red, green: green, blue: blue, alpha: alpha)
}

func draw(size: Int, appIcon: Bool = true) -> Data {
    let context = CGContext(
        data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: size * 4,
        space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!
    let scale = CGFloat(size) / 1024
    context.translateBy(x: 0, y: CGFloat(size))
    context.scaleBy(x: scale, y: -scale)

    let tile = CGPath(roundedRect: CGRect(x: 60, y: 60, width: 904, height: 904),
                      cornerWidth: 205, cornerHeight: 205, transform: nil)
    context.saveGState()
    let background = CGGradient(
        colorsSpace: colorSpace,
        colors: [color(1, 0.991, 0.969), color(0.882, 0.881, 0.856)] as CFArray,
        locations: [0, 1]
    )!
    if appIcon {
        context.addPath(tile)
        context.clip()
        context.drawLinearGradient(background, start: CGPoint(x: 512, y: 80),
                                   end: CGPoint(x: 512, y: 970),
                                   options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    }

    let opticalOffset: CGFloat = -16
    let sunCenter = CGPoint(x: 512, y: 507 + opticalOffset)
    let sunRadius: CGFloat = 129
    let sun = CGRect(x: sunCenter.x - sunRadius, y: sunCenter.y - sunRadius,
                     width: 2 * sunRadius, height: 2 * sunRadius)
    let glow = CGGradient(
        colorsSpace: colorSpace,
        colors: [CGColor(srgbRed: 1, green: 0.69, blue: 0.47, alpha: 0.18),
                 CGColor(srgbRed: 1, green: 0.69, blue: 0.47, alpha: 0)] as CFArray,
        locations: [0, 1]
    )!
    if appIcon {
        context.drawRadialGradient(glow, startCenter: sunCenter, startRadius: 92,
                                   endCenter: sunCenter, endRadius: 265, options: [.drawsBeforeStartLocation])
    }
    context.restoreGState()

    context.saveGState()
    if !appIcon {
        context.translateBy(x: 512, y: 512)
        context.scaleBy(x: 1.36, y: 1.36)
        context.translateBy(x: -512, y: -533)
    }
    let halo = CGGradient(
        colorsSpace: colorSpace,
        colors: [color(1, 0.65, 0.37, 0), color(1, 0.62, 0.35, 0.51),
                 color(1, 0.67, 0.39, 0.34), color(1, 0.73, 0.48, 0)] as CFArray,
        locations: [0, 0.32, 0.61, 1]
    )!
    context.drawRadialGradient(halo, startCenter: sunCenter, startRadius: sunRadius + 8,
                               endCenter: sunCenter, endRadius: sunRadius + 45, options: [])
    context.addEllipse(in: sun)
    context.clip()
    let sunrise = CGGradient(
        colorsSpace: colorSpace,
        colors: [color(1, 0.65, 0.40), color(0.86, 0.34, 0.26)] as CFArray,
        locations: [0, 1]
    )!
    context.drawLinearGradient(sunrise, start: CGPoint(x: sun.midX, y: sun.minY),
                               end: CGPoint(x: sun.midX, y: sun.midY + 55),
                               options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    context.restoreGState()

    context.saveGState()
    context.translateBy(x: 0, y: opticalOffset)

    func spread(top: CGFloat, bottom: CGFloat, outer: CGFloat) -> CGPath {
        let path = CGMutablePath()
        let leftTop = CGPoint(x: outer + 36, y: top + 4)
        let leftBottom = CGPoint(x: outer + 12, y: bottom - 38)
        let rightTop = CGPoint(x: 1024 - leftTop.x, y: leftTop.y)
        let rightBottom = CGPoint(x: 1024 - leftBottom.x, y: leftBottom.y)
        path.move(to: CGPoint(x: 512, y: top + 59))
        path.addCurve(to: leftTop, control1: CGPoint(x: 434, y: top + 4),
                      control2: CGPoint(x: 330, y: top - 14))
        path.addQuadCurve(to: CGPoint(x: leftTop.x - 13, y: leftTop.y + 15),
                          control: CGPoint(x: leftTop.x - 13, y: leftTop.y + 3))
        path.addLine(to: CGPoint(x: outer, y: leftBottom.y - 14))
        path.addQuadCurve(to: leftBottom, control: CGPoint(x: outer - 2, y: leftBottom.y + 2))
        path.addCurve(to: CGPoint(x: 484, y: bottom - 3), control1: CGPoint(x: 296, y: bottom - 56),
                      control2: CGPoint(x: 396, y: bottom - 46))
        path.addQuadCurve(to: CGPoint(x: 540, y: bottom - 3), control: CGPoint(x: 512, y: bottom + 12))
        path.addCurve(to: rightBottom, control1: CGPoint(x: 628, y: bottom - 46),
                      control2: CGPoint(x: 728, y: bottom - 56))
        path.addQuadCurve(to: CGPoint(x: 1024 - outer, y: rightBottom.y - 14),
                          control: CGPoint(x: 1026 - outer, y: rightBottom.y + 2))
        path.addLine(to: CGPoint(x: rightTop.x + 13, y: rightTop.y + 15))
        path.addQuadCurve(to: rightTop, control: CGPoint(x: rightTop.x + 13, y: rightTop.y + 3))
        path.addCurve(to: CGPoint(x: 512, y: top + 59), control1: CGPoint(x: 694, y: top - 14),
                      control2: CGPoint(x: 590, y: top + 4))
        path.closeSubpath()
        return path
    }
    context.addPath(spread(top: 444, bottom: 760, outer: 173))
    context.setFillColor(color(0.18, 0.23, 0.27))
    context.fillPath()
    context.addPath(spread(top: 434, bottom: 740, outer: 181))
    context.setFillColor(color(0.63, 0.55, 0.47))
    context.fillPath()
    context.addPath(spread(top: 424, bottom: 725, outer: 187))
    context.setFillColor(color(0.83, 0.75, 0.65))
    context.fillPath()

    func page(mirrored: Bool) {
        context.saveGState()
        if mirrored {
            context.translateBy(x: 1024, y: 0)
            context.scaleBy(x: -1, y: 1)
        }
        let paper = CGMutablePath()
        paper.move(to: CGPoint(x: 512, y: 485))
        paper.addCurve(to: CGPoint(x: 233, y: 427), control1: CGPoint(x: 428, y: 433),
                       control2: CGPoint(x: 338, y: 413))
        paper.addQuadCurve(to: CGPoint(x: 220, y: 440), control: CGPoint(x: 220, y: 429))
        paper.addLine(to: CGPoint(x: 191, y: 677))
        paper.addQuadCurve(to: CGPoint(x: 207, y: 686), control: CGPoint(x: 190, y: 689))
        paper.addCurve(to: CGPoint(x: 512, y: 726), control1: CGPoint(x: 316, y: 671),
                       control2: CGPoint(x: 420, y: 685))
        paper.closeSubpath()
        context.addPath(paper)
        context.clip()
        let outerPage = mirrored ? color(1, 0.988, 0.948) : color(0.992, 0.971, 0.922)
        let shading = CGGradient(
            colorsSpace: colorSpace,
            colors: [outerPage, color(0.87, 0.79, 0.68)] as CFArray,
            locations: [0.52, 1]
        )!
        context.drawLinearGradient(shading, start: CGPoint(x: 224, y: 590),
                                   end: CGPoint(x: 519, y: 590),
                                   options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])

        context.setStrokeColor(color(0.64, 0.54, 0.44))
        context.setLineCap(.round)
        context.setLineWidth(size <= 32 ? 17 : 10)
        context.move(to: CGPoint(x: 267, y: 518))
        context.addQuadCurve(to: CGPoint(x: 442, y: 538), control: CGPoint(x: 360, y: 508))
        if size > 16 {
            context.move(to: CGPoint(x: 263, y: 563))
            context.addQuadCurve(to: CGPoint(x: 412, y: 575), control: CGPoint(x: 338, y: 554))
        }
        context.strokePath()
        context.restoreGState()
    }
    page(mirrored: false)
    page(mirrored: true)
    context.restoreGState()

    let data = NSMutableData()
    let writer = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(writer, context.makeImage()!, nil)
    precondition(CGImageDestinationFinalize(writer))
    return data as Data
}

func length(_ size: Int) -> Data {
    var value = UInt32(size).bigEndian
    return withUnsafeBytes(of: &value) { Data($0) }
}

let iconSizes = [("icp4", 16), ("icp5", 32), ("icp6", 64), ("ic07", 128),
                 ("ic08", 256), ("ic09", 512), ("ic10", 1024)]
var entries = Data()
for (type, size) in iconSizes {
    let png = draw(size: size)
    entries += Data(type.utf8) + length(png.count + 8) + png
}
try draw(size: 512, appIcon: false).write(to: destination.appendingPathComponent("Logo.png"))
let icns = Data("icns".utf8) + length(entries.count + 8) + entries
try icns.write(to: destination.appendingPathComponent("Yomigoyomi.icns"))
