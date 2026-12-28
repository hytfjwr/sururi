// Draws the mark and everything that is made of it from the lines in art/mark/strokes.svg:
//
//   swift tools/make-icons.swift app build/icons   the icon of the app and the pictures of the input menu
//   swift tools/make-icons.swift web art/mark      the mark and the wordmark for the web, which are in the repository
//
// Lines and places are on a square of 1000 with the origin at the top left, as in SVG.
import AppKit

// MARK: The colours

struct Look {
    let name, ground, line, text: String
}

let light = Look(name: "light", ground: "#17795A", line: "#FFFFFF", text: "#14261F")
let dark = Look(name: "dark", ground: "#0C2B21", line: "#A6EBCB", text: "#E9F2EE")

func color(_ hex: String) -> CGColor {
    let value = Int(hex.dropFirst(), radix: 16)!
    return CGColor(
        srgbRed: CGFloat(value >> 16) / 255, green: CGFloat(value >> 8 & 255) / 255, blue: CGFloat(value & 255) / 255, alpha: 1)
}

// MARK: The lines

struct Stroke {
    let d: String
    let width: CGFloat

    /// What the line covers.
    var outline: CGPath {
        let path = CGMutablePath()
        let parts = d.split(separator: " ")
        var next = 0
        func number() -> CGFloat {
            defer { next += 1 }
            return CGFloat(Double(parts[next].drop { $0.isLetter })!)
        }
        func point() -> CGPoint { CGPoint(x: number(), y: number()) }
        while next < parts.count {
            switch parts[next].first! {
            case "M": path.move(to: point())
            case "L": path.addLine(to: point())
            case "C":
                let (first, second, end) = (point(), point(), point())
                path.addCurve(to: end, control1: first, control2: second)
            default: fatalError("a line has something other than M, L and C: \(parts[next])")
            }
        }
        return path.copy(strokingWithWidth: width, lineCap: .round, lineJoin: .round, miterLimit: 4)
    }
}

let source = try XMLDocument(contentsOf: URL(fileURLWithPath: "art/mark/strokes.svg"))
let strokes = Dictionary(uniqueKeysWithValues: try source.nodes(forXPath: "//*[local-name()='path']").map { node in
    let path = node as! XMLElement
    func value(_ name: String) -> String { path.attribute(forName: name)!.stringValue! }
    return (value("id"), Stroke(d: value("d"), width: CGFloat(Double(value("stroke-width"))!)))
})

/// A line at its place in a drawing.
struct Placed {
    let stroke: Stroke
    var x: CGFloat = 0
    var y: CGFloat = 0
    var scale: CGFloat = 1

    init(_ name: String, x: CGFloat = 0, y: CGFloat = 0, scale: CGFloat = 1) {
        (stroke, self.x, self.y, self.scale) = (strokes[name]!, x, y, scale)
    }

    var transform: CGAffineTransform { CGAffineTransform(translationX: x, y: y).scaledBy(x: scale, y: scale) }

    var box: CGRect {
        var transform = transform
        return stroke.outline.copy(using: &transform)!.boundingBoxOfPath
    }

    var svg: String {
        let place = x == 0 && y == 0 && scale == 1 ? "" : " transform=\"translate(\(text(x)) \(text(y))) scale(\(text(scale)))\""
        return "<path stroke-width=\"\(text(stroke.width))\"\(place) d=\"\(stroke.d)\"/>"
    }
}

func text(_ number: CGFloat) -> String {
    let rounded = (number * 1000).rounded() / 1000
    return rounded == rounded.rounded() ? String(Int(rounded)) : String(Double(rounded))
}

/// Letters beside each other, each with the room it takes.
func word(_ letters: [(String, CGFloat)], x: CGFloat = 0, y: CGFloat = 0, scale: CGFloat = 1) -> [Placed] {
    var left = x
    return letters.map { name, room in
        defer { left += room * scale }
        return Placed(name, x: left, y: y, scale: scale)
    }
}

let japanese: [(String, CGFloat)] = [("su", 1000), ("ru", 1000), ("ri", 930)]
let latin: [(String, CGFloat)] = [("S", 800), ("u", 750), ("r", 510), ("u", 750), ("r", 510), ("i", 340)]

// MARK: Pictures

func write(_ string: String, _ url: URL) throws { try Data(string.utf8).write(to: url) }

/// Fills the lines on a square of 1000 that is drawn into a frame. The origin of the context is at the bottom left.
func draw(_ lines: [Placed], in frame: CGRect, _ color: CGColor, _ context: CGContext) {
    context.saveGState()
    context.translateBy(x: frame.minX, y: frame.maxY)
    context.scaleBy(x: frame.width / 1000, y: -frame.height / 1000)
    context.setFillColor(color)
    for line in lines {
        context.saveGState()
        context.concatenate(line.transform)
        context.addPath(line.stroke.outline)
        context.fillPath()
        context.restoreGState()
    }
    context.restoreGState()
}

/// The mark on its ground. The ground is a part of the picture, 1 for all of it, with corners in the measure of the ground.
func picture(_ side: Int, ground: CGFloat, corner: CGFloat, _ url: URL) throws {
    guard let context = CGContext(
        data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { fatalError("no context") }
    let inset = CGFloat(side) * (1 - ground) / 2
    let plate = CGRect(x: 0, y: 0, width: side, height: side).insetBy(dx: inset, dy: inset)
    let radius = plate.width * corner
    context.addPath(CGPath(roundedRect: plate, cornerWidth: radius, cornerHeight: radius, transform: nil))
    context.setFillColor(color(light.ground))
    context.fillPath()
    draw([Placed(side <= 32 ? "mark-small" : "mark")], in: plate, color(light.line), context)
    let image = NSBitmapImageRep(cgImage: context.makeImage()!)
    try image.representation(using: .png, properties: [:])!.write(to: url)
}

// MARK: The app

@discardableResult
func run(_ arguments: [String]) throws -> Bool {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
    process.arguments = arguments
    process.standardOutput = FileHandle.nullDevice
    process.standardError = FileHandle.nullDevice
    try process.run()
    process.waitUntilExit()
    return process.terminationStatus == 0
}

/// For the menu bar: black on nothing, which the system colours.
func menuPicture(_ line: Placed, _ url: URL) {
    var page = CGRect(x: 0, y: 0, width: 16, height: 16)
    guard let context = CGContext(url as CFURL, mediaBox: &page, nil) else { fatalError("cannot write \(url.path)") }
    context.beginPDFPage(nil)
    draw([line], in: page.insetBy(dx: 1, dy: 1), CGColor(gray: 0, alpha: 1), context)
    context.endPDFPage()
    context.closePDF()
}

/// What Icon Composer would save. The system draws the glass, and its own looks for dark, clear and tinted.
func iconDocument(_ folder: URL) throws {
    func solid(_ hex: String) -> String {
        "{\"solid\": \"srgb:" + color(hex).components!.map { String(format: "%.5f", $0) }.joined(separator: ",") + "\"}"
    }
    func fills(_ values: [(String?, String)]) -> String {
        "[" + values.map { look, hex in
            "{" + (look.map { "\"appearance\": \"\($0)\", " } ?? "") + "\"value\": \(solid(hex))}"
        }.joined(separator: ", ") + "]"
    }
    let assets = folder.appendingPathComponent("Assets", isDirectory: true)
    try FileManager.default.createDirectory(at: assets, withIntermediateDirectories: true)
    try write(svg(CGRect(x: 0, y: 0, width: 1000, height: 1000), size: 1024, [Placed("mark")], light.line),
              assets.appendingPathComponent("mark.svg"))
    try write("""
        {
          "fill-specializations": \(fills([(nil, light.ground), ("dark", dark.ground)])),
          "groups": [{
            "layers": [{
              "fill-specializations": \(fills([(nil, light.line), ("dark", dark.line), ("tinted", "#FFFFFF")])),
              "glass": true,
              "image-name": "mark.svg",
              "name": "mark"
            }],
            "shadow": {"kind": "neutral", "opacity": 0.5},
            "translucency": {"enabled": false, "value": 0.5}
          }],
          "supported-platforms": {"squares": ["macOS"]}
        }

        """, folder.appendingPathComponent("icon.json"))
}

func makeApp(_ folder: URL) throws {
    menuPicture(Placed("mark-small", x: -70, y: -70, scale: 1.14), folder.appendingPathComponent("hiragana.pdf"))
    menuPicture(Placed("katakana"), folder.appendingPathComponent("katakana.pdf"))
    menuPicture(Placed("roman"), folder.appendingPathComponent("roman.pdf"))

    // macOS 26 and later draw the icon themselves from Assets.car, which needs an Xcode that knows Icon Composer.
    let document = folder.appendingPathComponent("AppIcon.icon", isDirectory: true)
    let compiled = folder.appendingPathComponent("compiled", isDirectory: true)
    let catalog = folder.appendingPathComponent("Assets.car")
    try? FileManager.default.removeItem(at: catalog)
    try? FileManager.default.removeItem(at: compiled)
    try FileManager.default.createDirectory(at: compiled, withIntermediateDirectories: true)
    try iconDocument(document)
    let done = try run([
        "xcrun", "actool", document.path, "--compile", compiled.path, "--app-icon", "AppIcon", "--platform", "macosx",
        "--minimum-deployment-target", "15.0", "--optimization", "space",
        "--output-partial-info-plist", compiled.appendingPathComponent("Info.plist").path,
    ])
    if done, FileManager.default.fileExists(atPath: compiled.appendingPathComponent("Assets.car").path) {
        try FileManager.default.moveItem(at: compiled.appendingPathComponent("Assets.car"), to: catalog)
    } else {
        print("note: this Xcode cannot compile AppIcon.icon, so the app gets the plain icon only (AppIcon.icns)")
    }

    // The plain icon, on the grid of macOS 15: the ground is 824 of 1024 points.
    let set = folder.appendingPathComponent("AppIcon.iconset", isDirectory: true)
    try? FileManager.default.removeItem(at: set)
    try FileManager.default.createDirectory(at: set, withIntermediateDirectories: true)
    for side in [16, 32, 128, 256, 512] {
        for scale in [1, 2] {
            let name = "icon_\(side)x\(side)\(scale == 2 ? "@2x" : "").png"
            try picture(side * scale, ground: 824 / 1024, corner: 185 / 824, set.appendingPathComponent(name))
        }
    }
    guard try run(["iconutil", "-c", "icns", set.path, "-o", folder.appendingPathComponent("AppIcon.icns").path]) else {
        fatalError("iconutil could not write AppIcon.icns")
    }
}

// MARK: The web

/// Lines as SVG that shows the box. They stay lines, so that a page can draw them as a brush would.
func svg(_ box: CGRect, size: CGFloat? = nil, title: String? = nil, ground: String = "", _ lines: [Placed], _ color: String) -> String {
    let frame = [box.minX, box.minY, box.width, box.height].map(text).joined(separator: " ")
    let side = size.map { " width=\"\(text($0))\" height=\"\(text($0))\"" } ?? ""
    return "<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"\(frame)\"\(side)\(title == nil ? "" : " role=\"img\"")>\n"
        + (title.map { "<title>\($0)</title>\n" } ?? "") + ground
        + "<g fill=\"none\" stroke=\"\(color)\" stroke-linecap=\"round\" stroke-linejoin=\"round\">\n"
        + lines.map { $0.svg + "\n" }.joined() + "</g>\n</svg>\n"
}

func makeWeb(_ folder: URL) throws {
    let square = CGRect(x: 0, y: 0, width: 1000, height: 1000)
    func plate(_ hex: String) -> String { "<rect width=\"1000\" height=\"1000\" rx=\"225\" fill=\"\(hex)\"/>\n" }
    func around(_ lines: [Placed]) -> CGRect { lines.map(\.box).reduce(CGRect.null) { $0.union($1) }.integral }
    func save(_ name: String, _ content: String) throws { try write(content, folder.appendingPathComponent(name)) }

    let mark = [Placed("mark")]
    let (kana, letters) = (word(japanese), word(latin))
    let beside = word(japanese, x: 1160, y: -100, scale: 0.67) + word(latin, x: 1162, y: 590, scale: 0.47)

    try save("mark-line.svg", svg(around(mark), title: "Sururi", mark, "currentColor"))
    try save("name-ja.svg", svg(around(kana), title: "するり", kana, "currentColor"))
    try save("name-en.svg", svg(around(letters), title: "Sururi", letters, "currentColor"))
    for look in [light, dark] {
        try save("mark-\(look.name).svg", svg(square, title: "Sururi", ground: plate(look.ground), mark, look.line))
        let inside = "<g fill=\"none\" stroke=\"\(look.line)\" stroke-linecap=\"round\" stroke-linejoin=\"round\">\(mark[0].svg)</g>\n"
        try save("logo-\(look.name).svg", svg(
            around(beside).union(square), title: "するり Sururi", ground: plate(look.ground) + inside, beside, look.text))
    }
    try save("favicon.svg", svg(square, ground: plate(light.ground), [Placed("mark-small")], light.line))
    try picture(32, ground: 1, corner: 0.225, folder.appendingPathComponent("favicon-32.png"))
    // The phone cuts the corners itself.
    try picture(180, ground: 1, corner: 0, folder.appendingPathComponent("touch-icon-180.png"))
}

let arguments = CommandLine.arguments.dropFirst()
guard arguments.count == 2, let folder = arguments.last.map({ URL(fileURLWithPath: $0, isDirectory: true) }) else {
    fatalError("usage: make-icons.swift app|web <folder>")
}
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
switch arguments.first {
case "app": try makeApp(folder)
case "web": try makeWeb(folder)
default: fatalError("usage: make-icons.swift app|web <folder>")
}
