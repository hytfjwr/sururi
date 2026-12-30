import CoreGraphics
import Metal
import simd
@testable import SururiUI
import Testing

/// The thread of the welcome on its way from page to page.
@MainActor @Suite struct LoomTests {
    /// All that there are. Going back takes the same way.
    nonisolated static let ways: [(from: Figure, to: Figure)] = [
        (.mark, .check), (.mark, .globe), (.mark, .paper), (.check, .globe), (.check, .paper), (.globe, .paper), (.paper, .short), (.mark, .short),
    ]
    private static let painter = Painter()
    private static let size = WelcomeSky.figureSize(WelcomePlace(screen: CGSize(width: 1680, height: 1050), lift: 0)), margin = WelcomeSky.margin

    /// It would be cut off where the picture ends.
    @Test(arguments: ways) func itStaysInItsPicture(way: (from: Figure, to: Figure)) {
        let outside = Track(from: way.from.stroke, to: way.to.stroke).spots.filter { spot in
            // Where the threads are free, they lie up to 55 to either side.
            let wide = simd_mix(55, Float(spot.brush), Float(spot.hold)), at = spot.at + Self.margin
            return min(at.x, at.y, Self.size.x - at.x, Self.size.y - at.y) < wide
        }
        #expect(outside.isEmpty, "\(outside.first?.at ?? .zero)")
    }

    /// The colours of a picture at one pixel for each point, from the top left of the page.
    private struct Colors {
        private var bytes: [UInt8]
        let width: Int, height: Int

        @MainActor init(_ drawing: Drawing, _ painter: Painter) throws {
            (width, height) = (Int(LoomTests.size.x), Int(LoomTests.size.y))
            let paper = try #require(Painter.Paper(painter, size: LoomTests.size, margin: LoomTests.margin, scale: 1))
            let target = try #require(painter.texture(width, height, Painter.format, .shared)), commands = try #require(painter.queue.makeCommandBuffer())
            painter.draw(drawing, on: paper, into: target, commands)
            commands.commit()
            commands.waitUntilCompleted()
            bytes = [UInt8](repeating: 0, count: width * height * 4)
            target.getBytes(&bytes, bytesPerRow: width * 4, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
        }

        func strongest(_ x: some Sequence<Int>, _ y: some Sequence<Int>) -> UInt8 {
            var out: UInt8 = 0
            for y in y { for x in x { for i in 0..<4 { out = max(out, bytes[(y * width + x) * 4 + i]) } } }
            return out
        }
    }

    /// All of it is to be seen, however long the way is, and nothing of it at the edges of the picture.
    @Test(arguments: ways, [false, true]) func itIsWhole(way: (from: Figure, to: Figure), isDark: Bool) throws {
        guard let painter = Self.painter else { return }
        let loom = Loom(painter, isDark ? .dark : .light, figure: way.from)
        loom.go(to: way.to)
        var places = 0
        while !loom.isResting {
            for _ in 0..<15 { loom.advance(by: 1.0 / 60) }
            let drawing = loom.picture(), colors = try Colors(drawing, painter), (strand, painted) = try #require(drawing.strands.first)
            let edges = [colors.strongest([0, colors.width - 1], 0..<colors.height), colors.strongest(0..<colors.width, [0])]
            #expect(edges.max()! < 6, "\(edges) at \(loom.time)")
            // The threads do not begin and end at one place.
            for far in stride(from: strand.tail + 140, to: strand.head - 140, by: 40) {
                let spots = painted.track.spots, at = spots[Int(far / strand.total * Float(spots.count - 1))].at + Self.margin
                let x = Int(at.x), y = Int(at.y)
                #expect(colors.strongest(stride(from: x - 48, through: x + 48, by: 2), stride(from: y - 48, through: y + 48, by: 2)) > 120, "\(at - Self.margin) at \(loom.time)")
                places += 1
            }
        }
        #expect(places > 50)
    }
}
