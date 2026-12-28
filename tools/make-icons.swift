// Draws the icons into a folder: `swift tools/make-icons.swift <folder>`.
//
// The letters are drawn with strokes of our own rather than with a font, on a square of 100 × 100
// with the origin at the bottom left.
import AppKit

let hiragana = CGMutablePath() // す
hiragana.move(to: CGPoint(x: 8, y: 73))
hiragana.addLine(to: CGPoint(x: 92, y: 75))
hiragana.move(to: CGPoint(x: 57, y: 95))
hiragana.addLine(to: CGPoint(x: 57, y: 46))
hiragana.addCurve(to: CGPoint(x: 44, y: 29), control1: CGPoint(x: 57, y: 36), control2: CGPoint(x: 52, y: 29))
hiragana.addCurve(to: CGPoint(x: 30, y: 43), control1: CGPoint(x: 35, y: 29), control2: CGPoint(x: 30, y: 35))
hiragana.addCurve(to: CGPoint(x: 44, y: 57), control1: CGPoint(x: 30, y: 51), control2: CGPoint(x: 36, y: 57))
hiragana.addCurve(to: CGPoint(x: 59, y: 38), control1: CGPoint(x: 54, y: 57), control2: CGPoint(x: 59, y: 50))
hiragana.addCurve(to: CGPoint(x: 33, y: 5), control1: CGPoint(x: 59, y: 22), control2: CGPoint(x: 50, y: 11))

let katakana = CGMutablePath() // ス
katakana.move(to: CGPoint(x: 18, y: 84))
katakana.addLine(to: CGPoint(x: 77, y: 84))
katakana.addCurve(to: CGPoint(x: 10, y: 10), control1: CGPoint(x: 70, y: 52), control2: CGPoint(x: 44, y: 24))
katakana.move(to: CGPoint(x: 53.6, y: 40.3))
katakana.addLine(to: CGPoint(x: 90, y: 11))

let roman = CGMutablePath() // A
roman.move(to: CGPoint(x: 14, y: 9))
roman.addLine(to: CGPoint(x: 50, y: 91))
roman.addLine(to: CGPoint(x: 86, y: 9))
roman.move(to: CGPoint(x: 27, y: 36))
roman.addLine(to: CGPoint(x: 73, y: 36))

func draw(_ path: CGPath, in frame: CGRect, width: CGFloat, color: CGColor, _ context: CGContext) {
    context.saveGState()
    context.translateBy(x: frame.minX, y: frame.minY)
    context.scaleBy(x: frame.width / 100, y: frame.height / 100)
    context.addPath(path)
    context.setLineWidth(width)
    context.setLineCap(.round)
    context.setLineJoin(.round)
    context.setStrokeColor(color)
    context.strokePath()
    context.restoreGState()
}

/// For the menu bar: black on nothing, which the system colours.
func menuIcon(_ path: CGPath, _ url: URL) {
    var page = CGRect(x: 0, y: 0, width: 16, height: 16)
    guard let context = CGContext(url as CFURL, mediaBox: &page, nil) else { fatalError("cannot write \(url.path)") }
    context.beginPDFPage(nil)
    draw(path, in: page.insetBy(dx: 1.5, dy: 1.5), width: 10.5, color: CGColor(gray: 0, alpha: 1), context)
    context.endPDFPage()
    context.closePDF()
}

/// The icon of the app, on the grid that macOS uses: 824 of 1024 points, with rounded corners.
func appIcon(_ side: Int, _ url: URL) {
    guard let context = CGContext(
        data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { fatalError("no context") }
    let unit = CGFloat(side) / 1024
    context.scaleBy(x: unit, y: unit)
    let plate = CGRect(x: 100, y: 100, width: 824, height: 824)
    context.addPath(CGPath(roundedRect: plate, cornerWidth: 185, cornerHeight: 185, transform: nil))
    context.clip()
    let colors = [CGColor(srgbRed: 0.27, green: 0.72, blue: 0.78, alpha: 1), CGColor(srgbRed: 0.07, green: 0.36, blue: 0.55, alpha: 1)]
    let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors as CFArray, locations: [0, 1])!
    context.drawLinearGradient(gradient, start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 100), options: [])
    draw(hiragana, in: plate.insetBy(dx: 150, dy: 150), width: 10, color: CGColor(gray: 1, alpha: 1), context)
    let image = NSBitmapImageRep(cgImage: context.makeImage()!)
    try! image.representation(using: .png, properties: [:])!.write(to: url)
}

guard CommandLine.arguments.count == 2 else { fatalError("usage: make-icons.swift <folder>") }
let folder = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
let set = folder.appendingPathComponent("AppIcon.iconset", isDirectory: true)
try FileManager.default.createDirectory(at: set, withIntermediateDirectories: true)
menuIcon(hiragana, folder.appendingPathComponent("hiragana.pdf"))
menuIcon(katakana, folder.appendingPathComponent("katakana.pdf"))
menuIcon(roman, folder.appendingPathComponent("roman.pdf"))
for side in [16, 32, 128, 256, 512] {
    appIcon(side, set.appendingPathComponent("icon_\(side)x\(side).png"))
    appIcon(side * 2, set.appendingPathComponent("icon_\(side)x\(side)@2x.png"))
}
