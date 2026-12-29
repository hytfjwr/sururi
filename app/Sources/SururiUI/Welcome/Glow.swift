import CoreGraphics
import simd

/// How the welcome lies on the screen.
enum WelcomeManner: String {
    /// The light stays at the lower edge, and the desktop goes on around it.
    case melting
    /// All of the desktop goes soft behind it.
    case wrapping
}

/// Where the page is on the screen. Lengths are in points.
struct WelcomePlace {
    var screen: CGSize
    /// What the page keeps free under itself, for the Dock.
    var lift: CGFloat
    var left: CGFloat { ((screen.width - WelcomeStage.size.width) / 2).rounded() }
    var top: CGFloat { screen.height - lift - WelcomeStage.size.height }
    /// The page in the corner.
    var corner: CGPoint { CGPoint(x: screen.width - WelcomeAside.size.width - 20, y: screen.height - WelcomeAside.size.height - 20) }
}

/// The light over the screen. It wells up from the lower edge, stays as the ground of the words, flows into
/// the corner to make room, and sinks back to where it came from. Like the loom it knows no clock.
@MainActor
final class Glow {
    enum Page: Equatable { case gone, page(WelcomePage), corner }

    /// Everything of it that moves from page to page.
    private struct Shape {
        /// How far the colours come up, where they are highest, and how far they reach along the whole edge.
        var energy: Float = 0
        var hill = Point.zero
        var edge: Float = 0
        var words = Frame.Color.zero, figure = Frame.Color.zero, corner = Frame.Color.zero
        var veil: Float = 0

        func mixed(_ other: Shape, _ share: Float) -> Shape {
            func mix(_ a: Frame.Color, _ b: Frame.Color) -> Frame.Color { a + (b - a) * share }
            return Shape(
                energy: simd_mix(energy, other.energy, share), hill: hill + (other.hill - hill) * share, edge: simd_mix(edge, other.edge, share),
                words: mix(words, other.words), figure: mix(figure, other.figure), corner: mix(corner, other.corner), veil: simd_mix(veil, other.veil, share))
        }
    }

    let look: WelcomeLook
    let manner: WelcomeManner
    let place: WelcomePlace
    private var from: Shape, to: Shape
    private var since = 0.0, length = 1.0
    private var drift = 3.0
    /// Seconds since it began to well up.
    private(set) var time = 0.0
    private let moves: Bool

    static let start = 0.9

    init(_ look: WelcomeLook, _ manner: WelcomeManner, _ place: WelcomePlace, moves: Bool = true) {
        (self.look, self.manner, self.place, self.moves) = (look, manner, place, moves)
        from = Shape()
        to = from
        from = shape(.gone)
        to = from
        go(to: .page(.title), over: 4.6, after: 1.0)
    }

    func go(to page: Page, over seconds: Double = 2.4, after wait: Double = 0) {
        from = now
        to = shape(page)
        (since, length) = (-wait, moves ? seconds : 0.5)
    }

    func advance(by seconds: Double) {
        time += seconds
        since += seconds
        if moves { drift += seconds }
    }

    private var now: Shape { from.mixed(to, Float(Ease.both(since / length))) }
    /// How soft the desktop is behind it, from 0 to 1.
    var softness: Double { manner == .wrapping ? Double(now.veil / Self.veil) : 0 }
    private static let veil: Float = 0.46

    /// Dense from the lower edge up to `top`, between two places of the page.
    private func body(_ left: CGFloat, _ right: CGFloat, _ top: CGFloat, _ most: Float) -> Frame.Color {
        let high = place.lift + WelcomeStage.size.height - top
        return Frame.Color(Float(place.left + (left + right) / 2), Float((right - left) / 2), Float(high), most)
    }

    private func shape(_ page: Page) -> Shape {
        let dense: Float = manner == .wrapping ? 0.94 : 1
        let right = Float(place.screen.width - place.left) / 520
        // Under the edge, where nothing of them is seen.
        func sunk(_ body: Frame.Color) -> Frame.Color { Frame.Color(body.x, body.y, -330, body.w) }
        let cornerBody = Frame.Color(Float(place.corner.x + 175), 185, 262, 1)
        var shape = Shape()
        shape.corner = sunk(cornerBody)
        shape.veil = manner == .wrapping ? Self.veil : 0
        shape.edge = look.isDark ? 0.18 : 0.25
        let (x, y): (Float, Float) = look.isDark ? (1.22, 0) : (1.50, 0.62)
        func set(_ energy: Float, _ hill: Float, words: (CGFloat, CGFloat, CGFloat), figure: (CGFloat, CGFloat, CGFloat, Float)) {
            shape.energy = look.isDark ? energy * 1.05 : energy * 0.68
            shape.hill = Point(x + hill, y)
            shape.words = body(words.0, words.1, words.2, dense)
            shape.figure = body(figure.0, figure.1, figure.2, figure.3 * (manner == .wrapping ? 0.7 : 1))
        }
        switch page {
        case .page(.title): set(1, 0.03, words: (30, 390, 236), figure: (520, 740, 90, 0.72))
        case .page(.add): set(0.90, -0.10, words: (30, 340, 196), figure: (540, 720, 120, 0.72))
        case .page(.select): set(0.92, 0.06, words: (30, 420, 176), figure: (550, 710, 120, 0.72))
        case .page(.type): set(0.62, 0.05, words: (30, 790, 76), figure: (200, 600, 90, 0.4))
        case .page(.short): set(0.72, 0.05, words: (30, 350, 196), figure: (420, 780, 84, 0.93))
        case .page(.settings): set(0.82, -0.02, words: (30, 420, 196), figure: (450, 780, 84, 0.85))
        case .corner:
            set(0.62, 0, words: (30, 390, 236), figure: (520, 740, 90, 0.72))
            shape.energy = look.isDark ? 0.66 : 0.27
            shape.hill = Point(right - 0.02, look.isDark ? 0 : 0.45)
            (shape.words, shape.figure, shape.corner) = (sunk(shape.words), sunk(shape.figure), cornerBody)
            (shape.veil, shape.edge) = (0, 0)
        case .gone:
            set(0, 0, words: (30, 390, 236), figure: (520, 740, 90, 0.72))
            shape.energy = look.isDark ? -0.4 : -0.5
            (shape.words, shape.figure) = (sunk(shape.words), sunk(shape.figure))
            (shape.veil, shape.edge) = (0, 0)
        }
        return shape
    }

    /// The picture of it. The threads shine on it, so it asks for theirs.
    func frame(with threads: Frame?) -> Frame {
        let shape = now
        var frame = look.frame
        frame.time = Float(drift)
        frame.energy = shape.energy
        frame.hill = shape.hill
        frame.body = (shape.words, shape.figure, shape.corner)
        frame.veil = shape.veil
        // At first it wells up far over what stays.
        let surge = moves ? Float(Ease.both(time / 2.3) * (1 - Ease.both((time - 2.1) / 3.2))) : 0
        frame.rise = max(shape.edge, surge)
        frame.place = Frame.Color(Float(place.left), Float(place.lift), 0, 0)
        frame.glow = threads?.glow ?? 0
        frame.light = threads?.light ?? frame.light
        return frame
    }
}
