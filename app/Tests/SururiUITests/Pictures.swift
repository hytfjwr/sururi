import AppKit
import SururiCore
import Testing

/// A history of made-up sentences.
func samplePast() throws -> Past {
    let session = Session(dictionary: dictionary) { 1_799_900_000 }
    var rows: [UInt8] = []
    for sentence in ["kaiginosiryouwookurimasu", "kaiginojikanwohenkousitaidesu", "kaigisituwoyoyakusimasita"] {
        for key in keys(sentence) + [KeyPress(.space), KeyPress(.enter)] { rows += session.handle(key).rows }
    }
    return Past(main: .empty, recent: try HistoryIndex.empty.adding(rows))
}

/// Draws a view into build/ui/<name>.png. `ground` is for a view that has none of its own.
@MainActor
func picture(_ view: NSView, size: NSSize, look: NSAppearance.Name, name: String, ground: NSColor? = nil) throws {
    let back = NSView(frame: NSRect(origin: .zero, size: NSSize(width: size.width + 40, height: size.height + 40)))
    back.appearance = NSAppearance(named: look)
    back.wantsLayer = true
    let drawn = view.bounds.size
    view.frame = NSRect(x: 20, y: 20, width: size.width, height: size.height)
    // What is behind a window, so that its edge can be seen.
    let desk = NSBox(frame: back.bounds)
    desk.boxType = .custom
    desk.borderWidth = 0
    desk.fillColor = ground ?? (look == .aqua ? NSColor(white: 0.86, alpha: 1) : NSColor(white: 0.05, alpha: 1))
    back.addSubview(desk)
    back.addSubview(view)
    if drawn.width * 1.01 < size.width, drawn.width > 0 { view.setBoundsSize(drawn) }
    let image = try #require(NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: Int(back.bounds.width) * 2, pixelsHigh: Int(back.bounds.height) * 2, bitsPerSample: 8,
        samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
    image.size = back.bounds.size
    back.cacheDisplay(in: back.bounds, to: image)
    let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appending(path: "../../../build/ui").standardizedFileURL
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    try #require(image.representation(using: .png, properties: [:])).write(to: folder.appending(path: name + ".png"))
}
