import AppKit
import ImageIO
import UniformTypeIdentifiers

/// Puts frames into an animated PNG. ImageIO writes every frame whole and in full colour, which makes a
/// large file, so it only compresses here. Of each frame just the part that has changed is kept, in that
/// part the points that are as before are left clear, and all frames share 255 colours.
@MainActor
final class Movie {
    private struct Frame {
        var x = 0, y = 0, width: Int, height: Int
        /// Colours, with zero for the points that have not changed.
        var pixels: [UInt32]
        var milliseconds: Int
    }

    struct Failure: Error { var what: String }

    private let width: Int
    private let height: Int
    private var frames: [Frame] = []
    private var last: [UInt32]

    /// How many pixels a point of the stage has in each direction.
    static let scale = 2

    init(_ size: NSSize) {
        width = Int(size.width) * Self.scale
        height = Int(size.height) * Self.scale
        last = Array(repeating: 0, count: width * height)
    }

    var count: Int { frames.count }

    static func draw(_ view: NSView) throws -> CGImage {
        let size = view.bounds.size
        guard let bitmap = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int(size.width) * scale, pixelsHigh: Int(size.height) * scale, bitsPerSample: 8,
            samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        )?.retagging(with: .sRGB) else { throw Failure(what: "no bitmap") }
        bitmap.size = size
        view.cacheDisplay(in: view.bounds, to: bitmap)
        guard let image = bitmap.cgImage else { throw Failure(what: "no picture") }
        return image
    }

    func add(_ image: CGImage, milliseconds: Int) throws {
        let pixels = try pixels(of: image)
        guard let box = changed(from: last, to: pixels) else {
            guard !frames.isEmpty else { throw Failure(what: "an empty frame") }
            frames[frames.count - 1].milliseconds += milliseconds
            return
        }
        // The first frame of an animated PNG has to be whole.
        let (left, top, right, bottom) = frames.isEmpty ? (0, 0, width, height) : box
        var part: [UInt32] = []
        part.reserveCapacity((right - left) * (bottom - top))
        for y in top..<bottom {
            for i in y * width + left..<y * width + right { part.append(pixels[i] == last[i] ? 0 : pixels[i]) }
        }
        frames.append(Frame(x: left, y: top, width: right - left, height: bottom - top, pixels: part, milliseconds: milliseconds))
        last = pixels
    }

    /// The form is described in the PNG specification, under acTL, fcTL and fdAT.
    func file() throws -> Data {
        let palette = palette()
        var places: [UInt32: UInt8] = [0: 0]
        var out = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
        // Eight bits a point that say which colour of the table it has.
        out += Self.chunk("IHDR", Self.big(width) + Self.big(height) + Data([8, 3, 0, 0, 0]))
        out += Self.chunk("sRGB", Data([0]))
        out += Self.chunk("acTL", Self.big(frames.count) + Self.big(0))
        out += Self.chunk("PLTE", Data(palette.flatMap { [$0.red, $0.green, $0.blue] }))
        out += Self.chunk("tRNS", Data(palette.map(\.alpha)))
        var sequence = 0
        for (i, frame) in frames.enumerated() {
            var control = Data()
            for value in [sequence, frame.width, frame.height, frame.x, frame.y] { control += Self.big(value) }
            control += Self.big(frame.milliseconds << 16 | 1000)
            control += [0, 1] // It is drawn over the one before, and stays for the next one.
            out += Self.chunk("fcTL", control)
            sequence += 1
            let bytes = frame.pixels.map { color in
                if let place = places[color] { return place }
                let place = UInt8(Self.nearest(color, palette))
                places[color] = place
                return place
            }
            for data in try Self.compressed(bytes, frame.width, frame.height) {
                if i == 0 {
                    out += Self.chunk("IDAT", data)
                } else {
                    out += Self.chunk("fdAT", Self.big(sequence) + data)
                    sequence += 1
                }
            }
        }
        return out + Self.chunk("IEND", Data())
    }

    static func png(_ image: CGImage) throws -> Data {
        let data = NSMutableData()
        guard let writer = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else {
            throw Failure(what: "no writer")
        }
        // Flat colours with letters on them are smallest without a filter.
        let options = [kCGImagePropertyPNGDictionary: [kCGImagePropertyPNGCompressionFilter: IMAGEIO_PNG_FILTER_NONE]]
        CGImageDestinationAddImage(writer, image, options as CFDictionary)
        guard CGImageDestinationFinalize(writer) else { throw Failure(what: "not written") }
        return data as Data
    }

    /// The points of a picture with a table of colours, as a PNG holds them.
    private static func compressed(_ bytes: [UInt8], _ width: Int, _ height: Int) throws -> [Data] {
        // Any table with 256 colours will do, since the real one is written by `file`.
        let table = (0..<256).flatMap { [UInt8($0), UInt8($0), UInt8(255 - $0)] }
        guard let colors = CGColorSpace(indexedBaseSpace: CGColorSpace(name: CGColorSpace.sRGB)!, last: 255, colorTable: table),
              let provider = CGDataProvider(data: Data(bytes) as CFData),
              let image = CGImage(
                  width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: width, space: colors,
                  bitmapInfo: [], provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
        else { throw Failure(what: "no part") }
        let chunks = chunks(of: try png(image))
        guard let head = chunks.first(where: { $0.name == "IHDR" })?.data, head[8] == 8, head[9] == 3 else {
            throw Failure(what: "another kind of PNG")
        }
        return chunks.filter { $0.name == "IDAT" }.map(\.data)
    }

    // MARK: Colours

    private struct Color {
        var red: UInt8, green: UInt8, blue: UInt8, alpha: UInt8

        /// The point in memory: red comes first, and all are multiplied with the alpha.
        init(_ pixel: UInt32) {
            func part(_ i: UInt32) -> UInt32 { pixel >> (8 * i) & 255 }
            let alpha = part(3)
            func plain(_ i: UInt32) -> UInt8 { alpha == 0 ? 0 : UInt8(min(255, (part(i) * 255 + alpha / 2) / alpha)) }
            (red, green, blue) = (plain(0), plain(1), plain(2))
            self.alpha = UInt8(alpha)
        }

        /// How far two colours are apart, at most in one of their parts.
        func distance(_ other: Color) -> Int {
            func apart(_ a: UInt8, _ b: UInt8) -> Int { abs(Int(a) - Int(b)) }
            return max(apart(red, other.red), apart(green, other.green), apart(blue, other.blue), apart(alpha, other.alpha))
        }
    }

    /// The most frequent colours, and of the others those that are not too close to them. The first one is
    /// clear. A shadow is made of many colours close to each other, and would show steps without them.
    private func palette() -> [Color] {
        var counts: [UInt32: Int] = [:]
        for frame in frames { for pixel in frame.pixels where pixel != 0 { counts[pixel, default: 0] += 1 } }
        let colors = counts.sorted { ($0.value, $0.key) > ($1.value, $1.key) }.map { Color($0.key) }
        for gap in 1... {
            var chosen = [Color(0)] + colors.prefix(150)
            for color in colors.dropFirst(150) where !chosen.contains(where: { $0.distance(color) < gap }) {
                chosen.append(color)
                if chosen.count > 256 { break }
            }
            if chosen.count <= 256 { return chosen }
        }
        return []
    }

    private static func nearest(_ pixel: UInt32, _ palette: [Color]) -> Int {
        let color = Color(pixel)
        return palette.indices.dropFirst().min { palette[$0].distance(color) < palette[$1].distance(color) } ?? 0
    }

    // MARK: Pixels

    private func pixels(of image: CGImage) throws -> [UInt32] {
        var pixels = [UInt32](repeating: 0, count: width * height)
        let done = pixels.withUnsafeMutableBytes { bytes in
            let context = CGContext(
                data: bytes.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            context?.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return context != nil
        }
        guard done else { throw Failure(what: "no pixels") }
        return pixels
    }

    private func changed(from a: [UInt32], to b: [UInt32]) -> (left: Int, top: Int, right: Int, bottom: Int)? {
        var (left, top, right, bottom) = (width, height, 0, 0)
        for y in 0..<height {
            for x in 0..<width where a[y * width + x] != b[y * width + x] {
                left = min(left, x)
                right = max(right, x + 1)
                top = min(top, y)
                bottom = y + 1
            }
        }
        return right > left ? (left, top, right, bottom) : nil
    }

    // MARK: Chunks

    private static func big(_ value: Int) -> Data {
        withUnsafeBytes(of: UInt32(truncatingIfNeeded: value).bigEndian) { Data($0) }
    }

    private static func chunk(_ name: String, _ data: Data) -> Data {
        let body = Data(name.utf8) + data
        return big(data.count) + body + big(Int(checksum(body)))
    }

    private static func chunks(of png: Data) -> [(name: String, data: Data)] {
        var out: [(name: String, data: Data)] = []
        var at = 8
        while at + 8 <= png.count {
            let length = png[at..<at + 4].reduce(0) { $0 << 8 | Int($1) }
            let name = String(decoding: png[at + 4..<at + 8], as: UTF8.self)
            out.append((name, Data(png[at + 8..<at + 8 + length])))
            at += 12 + length
        }
        return out
    }

    private static let table: [UInt32] = (0..<256).map { n in
        (0..<8).reduce(UInt32(n)) { c, _ in c & 1 == 1 ? 0xEDB8_8320 ^ (c >> 1) : c >> 1 }
    }

    private static func checksum(_ data: Data) -> UInt32 {
        ~data.reduce(~UInt32(0)) { table[Int(($0 ^ UInt32($1)) & 255)] ^ ($0 >> 8) }
    }
}
