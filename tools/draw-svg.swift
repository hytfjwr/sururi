// Draws an SVG file into a PNG of the same size: `swift tools/draw-svg.swift <svg> <png>`.
import AppKit

guard CommandLine.arguments.count == 3 else { fatalError("usage: draw-svg.swift <svg> <png>") }
let (source, target) = (CommandLine.arguments[1], CommandLine.arguments[2])
guard let image = NSImage(contentsOfFile: source), image.isValid else { fatalError("cannot read \(source)") }
let page = CGRect(origin: .zero, size: image.size)
// Without transparency, so that no service puts a ground of its own behind it.
guard let context = CGContext(
    data: nil, width: Int(page.width), height: Int(page.height), bitsPerComponent: 8, bytesPerRow: 0,
    space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
else { fatalError("no context") }
NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
image.draw(in: page)
guard let picture = context.makeImage(),
      let png = NSBitmapImageRep(cgImage: picture).representation(using: .png, properties: [:])
else { fatalError("cannot draw \(source)") }
try png.write(to: URL(filePath: target))
