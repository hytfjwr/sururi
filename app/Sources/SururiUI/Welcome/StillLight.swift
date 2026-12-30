import CoreGraphics
import Foundation
import simd

/// The light as one picture, for a Mac whose graphics processor cannot draw it. The shapes are those of the
/// shader, but simpler: they are worked out for every eighth point, and only the grain for every one.
enum StillLight {
    static func draw(_ frame: Frame, _ size: CGSize) -> CGImage? {
        let width = Int(size.width), height = Int(size.height), step = 8
        guard width > 0, height > 0 else { return nil }
        let columns = width / step + 2, rows = height / step + 2
        // How far it is through the colours, and how dense it is.
        var coarse = [Point](repeating: .zero, count: columns * rows)
        for y in 0..<rows {
            let up = Float(frame.place.w > 0.5 ? y * step : height - y * step)
            for x in 0..<columns { coarse[y * columns + x] = light(frame, Point(Float(x * step), up)) }
        }
        let ramp = [frame.ramp.a, frame.ramp.b, frame.ramp.c, frame.ramp.d, frame.ramp.e, frame.ramp.f, frame.ramp.g, frame.ramp.h]
        let isDark = frame.dark > 0.5
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        for y in 0..<height {
            let row = y / step, down = Float(y % step) / Float(step)
            for x in 0..<width {
                let i = row * columns + x / step, right = Float(x % step) / Float(step)
                let upper = coarse[i] + (coarse[i + 1] - coarse[i]) * right
                let lower = coarse[i + columns] + (coarse[i + columns + 1] - coarse[i + columns]) * right
                let here = upper + (lower - upper) * down, cover = here.y
                let grain = chance(x, y) + chance(x + 71, y + 71) - 1
                // In the dark the last colours are those of folds, which there are none of here.
                let far = min(here.x, isDark ? 0.48 : 1) + grain * 0.15 * simd_smoothstep(-0.35, 0.05, here.x)
                let open = cover + grain * 1.2 * cover * (1 - cover)
                let edge = (isDark ? 0.05 : 0.135) * (1 - simd_smoothstep(0.4, 0.95, cover))
                let place = simd_clamp(max(far, edge), 0, 1) * 7, k = min(Int(place), 6)
                let color = ramp[k] + (ramp[k + 1] - ramp[k]) * simd_smoothstep(0, 1, place - Float(k)) + grain * 0.024
                let alpha = 1 - (1 - max(simd_clamp(open, 0, 1), simd_smoothstep(0.03, 0.12, far))) * (1 - frame.veil)
                let seen = simd_clamp(color, .zero, .one) * alpha * 255, at = (y * width + x) * 4
                (pixels[at], pixels[at + 1], pixels[at + 2], pixels[at + 3]) = (UInt8(seen.x), UInt8(seen.y), UInt8(seen.z), UInt8(alpha * 255))
            }
        }
        guard let colors = CGColorSpace(name: CGColorSpace.sRGB), let data = CGDataProvider(data: Data(pixels) as CFData) else { return nil }
        return CGImage(
            width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4, space: colors,
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue), provider: data, decode: nil, shouldInterpolate: false,
            intent: .defaultIntent)
    }

    /// `at` is measured from the lower left, or from the upper left if it hangs there.
    private static func light(_ frame: Frame, _ at: Point) -> Point {
        let p = Point((at.x - frame.place.x) / 520, 1 - at.y / 520)
        let bend = sin(p.x * 3.1 + p.y * 1.7) * 0.05 + sin(p.x * 5.3 - p.y * 4.1) * 0.03
        // One wide bow around a centre at the lower edge or below it.
        let far = (frame.hill.y + 0.02 + 0.62 * frame.energy - simd_distance(p, Point(frame.hill.x, 1 + frame.hill.y)) - bend) / 0.56
        let rim = (frame.rise * 0.6 + bend - at.y / 520) / 0.7
        var open: Float = 1
        for (i, body) in [frame.body.0, frame.body.1, frame.body.2].enumerated() {
            let soft: Float = i == 2 ? 150 : 230, foot = 1 - simd_clamp(at.y / max(body.z, 1), 0, 1)
            let out = simd_max(Point(abs(at.x - body.x) - body.y - 190 * foot * foot, at.y - body.z), .zero)
            open *= 1 - body.w * (1 - simd_smoothstep(0, soft, simd_length(out) + bend * soft))
        }
        return Point(frame.rise > 0 ? max(far, rim) : far, 1 - open)
    }

    /// From 0 to 1, always the same for a place.
    private static func chance(_ x: Int, _ y: Int) -> Float {
        var n = UInt32(truncatingIfNeeded: x) &* 374_761_393 &+ UInt32(truncatingIfNeeded: y) &* 668_265_263
        n = (n ^ (n >> 13)) &* 1_274_126_177
        return Float((n ^ (n >> 16)) & 0xFFFF) / 65535
    }
}
