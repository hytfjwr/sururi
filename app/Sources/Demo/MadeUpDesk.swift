import AppKit
@testable import SururiUI

/// A screen of 1440 by 900 points with a picture on it and some windows, all of it made up.
@MainActor
struct MadeUpDesk {
    static let size = CGSize(width: 1440, height: 900)
    static let scale: CGFloat = 2
    static let dock: CGFloat = 84

    /// The picture and the windows; the same with the Dock, gone soft; and the bars, which lie over it.
    let back: CGImage
    let soft: CGImage
    let bar: CGImage
    let dock: CGImage
    private let isDark: Bool

    init(isDark: Bool) throws {
        self.isDark = isDark
        let paint = Paint(isDark: isDark)
        back = try Self.make { paint.wall($0); paint.windows($0) }
        bar = try Self.make { paint.bar($0) }
        dock = try Self.make { paint.dock($0) }
        let whole = try Self.make { paint.wall($0); paint.windows($0); paint.dock($0) }
        // What macOS does behind a window with this material: a wide blur, stronger colours, and a grey over it.
        let image = CIImage(cgImage: whole), grey = isDark ? 0.157 : 0.965, share = isDark ? 0.40 : 0.48, end = isDark ? 0.08 : 0.96
        func plain(_ white: Double, _ alpha: Double = 1) -> CIImage { CIImage(color: CIColor(red: white, green: white, blue: white, alpha: alpha)) }
        let blurred = plain(end).cropped(to: image.extent).applyingFilter(
            isDark ? "CILightenBlendMode" : "CIDarkenBlendMode",
            parameters: [kCIInputBackgroundImageKey: plain(grey, share).cropped(to: image.extent).composited(
                over: image.clampedToExtent().applyingGaussianBlur(sigma: 30 * Self.scale).cropped(to: image.extent)
                    .applyingFilter("CIColorControls", parameters: ["inputSaturation": isDark ? 1.6 : 1.9]))])
        guard let soft = CIContext(options: [.workingColorSpace: NSNull()]).createCGImage(blurred, from: image.extent, format: .BGRA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)) else {
            throw Movie.Failure(what: "no desk")
        }
        self.soft = soft
    }

    /// Upside down, as AppKit's flipped views are.
    static func make(_ body: (CGContext) -> Void) throws -> CGImage {
        let c = try canvas(Int(size.width * scale), Int(size.height * scale))
        c.translateBy(x: 0, y: size.height * scale)
        c.scaleBy(x: scale, y: -scale)
        body(c)
        guard let image = c.makeImage() else { throw Movie.Failure(what: "no desk") }
        return image
    }
}

@MainActor
private struct Paint {
    let isDark: Bool

    func color(_ light: Int, _ dark: Int, _ alpha: Double = 1) -> CGColor { WelcomeLook.color(isDark ? dark : light, alpha).cgColor }

    func box(_ c: CGContext, _ rect: CGRect, _ radius: CGFloat, _ color: CGColor) {
        c.setFillColor(color)
        c.addPath(CGPath(roundedRect: rect, cornerWidth: min(radius, rect.width / 2, rect.height / 2), cornerHeight: min(radius, rect.height / 2, rect.width / 2), transform: nil))
        c.fillPath()
    }

    func slope(_ c: CGContext, _ colors: [CGColor], _ from: CGPoint, _ to: CGPoint) {
        guard let slope = CGGradient(colorsSpace: c.colorSpace, colors: colors as CFArray, locations: nil) else { return }
        c.drawLinearGradient(slope, start: from, end: to, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    }

    /// Hills in the morning, or at night.
    func wall(_ c: CGContext) {
        let (w, h) = (MadeUpDesk.size.width, MadeUpDesk.size.height)
        slope(c, [color(0x8CC4E8, 0x142447), color(0xBFE0E6, 0x2A3F6E), color(0xF7E3BF, 0x5B4A7A)], .zero, CGPoint(x: 0, y: h * 0.62))
        box(c, CGRect(x: 1010, y: 150, width: 130, height: 130), 65, color(0xFFF3D0, 0xE9E4F2, 0.9))
        let hills: [(CGFloat, CGFloat, CGFloat, Int, Int)] = [
            (470, 60, 0.0052, 0x86BFC4, 0x2C4672), (560, 74, 0.0041, 0x5CA3A6, 0x213A5E), (660, 66, 0.0060, 0x3E8486, 0x182C4B), (770, 50, 0.0047, 0x2B686D, 0x101F38),
        ]
        for (i, hill) in hills.enumerated() {
            let path = CGMutablePath()
            path.move(to: CGPoint(x: 0, y: h))
            for x in stride(from: CGFloat(0), through: w, by: 8) {
                let y = hill.0 - sin(x * hill.2 + CGFloat(i) * 2.1) * hill.1 - sin(x * hill.2 * 2.3 + CGFloat(i)) * hill.1 * 0.35
                path.addLine(to: CGPoint(x: x, y: y))
            }
            path.addLine(to: CGPoint(x: w, y: h))
            path.closeSubpath()
            c.addPath(path)
            c.setFillColor(color(hill.3, hill.4))
            c.fillPath()
        }
    }

    private func window(_ c: CGContext, _ rect: CGRect, _ ground: CGColor) {
        c.saveGState()
        c.setShadow(offset: CGSize(width: 0, height: -26), blur: 70, color: CGColor(gray: 0, alpha: 0.42))
        box(c, rect, 13, ground)
        c.restoreGState()
        for (i, hex) in [0xFF5F57, 0xFEBC2E, 0x28C840].enumerated() {
            box(c, CGRect(x: rect.minX + 16 + CGFloat(i) * 20, y: rect.minY + 15, width: 12, height: 12), 6, WelcomeLook.color(hex).cgColor)
        }
    }

    private func lines(_ c: CGContext, _ x: CGFloat, _ y: CGFloat, _ widths: [CGFloat], _ gap: CGFloat, _ color: CGColor, high: CGFloat = 8) {
        for (i, width) in widths.enumerated() where width > 0 {
            box(c, CGRect(x: x, y: y + CGFloat(i) * gap, width: width, height: high), 4, color)
        }
    }

    func windows(_ c: CGContext) {
        // A page of the web with pictures.
        let web = CGRect(x: 640, y: 70, width: 730, height: 590)
        window(c, web, color(0xFFFFFF, 0x24262B))
        box(c, CGRect(x: web.minX + 230, y: web.minY + 11, width: 300, height: 22), 8, color(0xEEF0F2, 0x34373E))
        lines(c, web.minX + 40, web.minY + 70, [330], 0, color(0x3B4048, 0xD8DAE0), high: 18)
        lines(c, web.minX + 40, web.minY + 106, [610, 560], 20, color(0xC3C7CE, 0x5A5E68))
        let pictures: [(Int, Int)] = [(0xF2B880, 0xA8673A), (0x7FB7D6, 0x35688A), (0x9CC79A, 0x4A7550), (0xD9A0B8, 0x85506A), (0xB7A8DC, 0x5D4F8C), (0xF0D37A, 0x9A7C2C)]
        for (i, picture) in pictures.enumerated() {
            let x = web.minX + 40 + CGFloat(i % 3) * 222, y = web.minY + 168 + CGFloat(i / 3) * 206
            box(c, CGRect(x: x, y: y, width: 206, height: 128), 8, color(picture.0, picture.1))
            lines(c, x, y + 142, [170, 120], 17, color(0xC3C7CE, 0x5A5E68))
        }
        // Mail or notes, with a list.
        let notes = CGRect(x: 60, y: 118, width: 640, height: 470)
        window(c, notes, color(0xFCFCFB, 0x1F2125))
        c.saveGState()
        c.addPath(CGPath(roundedRect: notes, cornerWidth: 13, cornerHeight: 13, transform: nil))
        c.clip()
        c.setFillColor(color(0xF0F1F3, 0x2A2C32))
        c.fill(CGRect(x: notes.minX, y: notes.minY + 42, width: 190, height: 430))
        c.setFillColor(color(0xCFE2F7, 0x2F4A6B))
        c.fill(CGRect(x: notes.minX + 8, y: notes.minY + 102, width: 174, height: 50))
        c.restoreGState()
        for i in 0..<7 { lines(c, notes.minX + 22, notes.minY + 62 + CGFloat(i) * 52, [110, 140], 16, color(0xB4B9C2, 0x646974), high: 7) }
        lines(c, notes.minX + 220, notes.minY + 66, [240], 0, color(0x3B4048, 0xD8DAE0), high: 15)
        lines(c, notes.minX + 220, notes.minY + 108, [370, 390, 340, 380, 210, 0, 385, 360, 392, 330, 372, 160, 0, 340, 388], 23, color(0xC3C7CE, 0x5A5E68))
        // Lines of a program.
        let code = CGRect(x: 180, y: 430, width: 600, height: 380)
        window(c, code, color(0x20242C, 0x14161A))
        let inks = [0xE58FB0, 0x8CC8F0, 0xB9BEC8, 0xF0C987, 0x9FD3A0]
        for i in 0..<13 {
            var x = code.minX + 30 + CGFloat([0, 1, 1, 2, 2, 1, 0, 0, 1, 2, 2, 1, 0][i]) * 22
            for k in 0..<(2 + (i * 7) % 3) {
                let width = CGFloat(40 + (i * 37 + k * 61) % 110)
                box(c, CGRect(x: x, y: code.minY + 56 + CGFloat(i) * 24, width: width, height: 8), 4, WelcomeLook.color(inks[(i + k * 2) % 5], 0.85).cgColor)
                x += width + 12
            }
        }
    }

    func bar(_ c: CGContext) {
        c.setFillColor(color(0xF6F7F8, 0x15171C, 0.86))
        c.fill(CGRect(x: 0, y: 0, width: MadeUpDesk.size.width, height: 26))
        let ink = color(0x4B5058, 0xC9CCD3)
        for (i, width) in [14, 46, 34, 40, 38, 46].enumerated() { box(c, CGRect(x: 18 + CGFloat(i) * 58, y: 9, width: CGFloat(width), height: 8), 4, ink) }
        for i in 0..<6 { box(c, CGRect(x: 1190 + CGFloat(i) * 40, y: 9, width: 20, height: 8), 4, ink) }
    }

    func dock(_ c: CGContext) {
        box(c, CGRect(x: 396, y: 828, width: 648, height: 64), 20, color(0xFFFFFF, 0x24262E, 0.52))
        let inks = [0x4C9BE8, 0xF2F3F5, 0xF29A4A, 0x62B86A, 0xE8606E, 0x8B7BD8, 0x3E4552, 0xF3C74D, 0x55B7B3, 0xC9CED6, 0xD977A6]
        for (i, ink) in inks.enumerated() {
            box(c, CGRect(x: 408 + CGFloat(i) * 57, y: 836, width: 48, height: 48), 12, WelcomeLook.color(ink, isDark ? 0.86 : 1).cgColor)
        }
    }
}
