import CoreGraphics
import simd

/// Where the page is on the screen. Lengths are in points, from the top left.
struct WelcomePlace: Equatable {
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
    enum Spot: Equatable { case gone, page(WelcomePage), corner }

    /// Everything of it that changes from page to page.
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

    private let look: WelcomeLook
    /// If the person wants less movement, one light fades into the next.
    private let moves: Bool
    var place: WelcomePlace { didSet { if place != oldValue { (from, to) = (shape(spot), shape(spot)) } } }
    private(set) var spot = Spot.gone
    private var from = Shape(), to = Shape()
    private var since = 0.0, length = 1.0
    private var drift = 3.0
    /// How fast it goes. More than 1 once the person does not want to wait.
    private var haste = 1.0
    /// Seconds since it began to well up.
    private(set) var time = 0.0

    /// When the rest of the opening begins.
    static let start = 0.9
    private static let fade = 0.5
    private static let veil: Float = 0.46

    init(_ look: WelcomeLook, _ place: WelcomePlace, moves: Bool = true) {
        (self.look, self.place, self.moves) = (look, place, moves)
        to = shape(.gone)
        go(to: .page(.title), over: 4.6, after: 1.0)
    }

    func go(to spot: Spot, over seconds: Double = 2.4, after wait: Double = 0) {
        from = moves ? now : to
        to = shape(spot)
        self.spot = spot
        (since, length) = moves ? (-wait, seconds) : (0, Self.fade)
    }

    func hurry() { haste = 4 }

    /// `flow` is how fast it drifts where it is, from 0 to 1.
    func advance(by seconds: Double, flow: Double = 1) {
        time += seconds * haste
        since += seconds * haste
        if moves { drift += seconds * flow }
        if hasArrived { haste = 1 }
    }

    var hasArrived: Bool { since >= length && time >= Self.surge }

    private var share: Float { Float(Ease.both(since / length)) }
    private var now: Shape { from.mixed(to, share) }
    /// How soft the desktop is behind it, from 0 to 1.
    var softness: Double { Double(now.veil / Self.veil) }

    // MARK: The shapes

    /// Dense from the lower edge up to `top`, between two places of the page.
    private func body(_ left: CGFloat, _ right: CGFloat, _ top: CGFloat, _ most: Float) -> Frame.Color {
        let high = place.lift + WelcomeStage.size.height - top
        return Frame.Color(Float(place.left + (left + right) / 2), Float((right - left) / 2), Float(high), most)
    }

    private func shape(_ spot: Spot) -> Shape {
        // Under the edge, where nothing of them is seen.
        func sunk(_ body: Frame.Color) -> Frame.Color { Frame.Color(body.x, body.y, -330, body.w) }
        let corner = Frame.Color(Float(place.corner.x + 175), 185, Float(WelcomeAside.size.height) + 6, 1)
        var shape = Shape()
        shape.corner = sunk(corner)
        shape.veil = Self.veil
        shape.edge = look.isDark ? 0.18 : 0.25
        let (x, y): (Float, Float) = look.isDark ? (1.22, 0) : (1.50, 0.62)
        func set(_ energy: Float, _ hill: Float, words: (CGFloat, CGFloat, CGFloat), figure: (CGFloat, CGFloat, CGFloat, Float)) {
            shape.energy = look.isDark ? energy * 1.05 : energy * 0.68
            shape.hill = Point(x + hill, y)
            shape.words = body(words.0, words.1, words.2, 0.94)
            shape.figure = body(figure.0, figure.1, figure.2, figure.3)
        }
        func sink() {
            (shape.words, shape.figure) = (sunk(shape.words), sunk(shape.figure))
            (shape.veil, shape.edge) = (0, 0)
        }
        switch spot {
        case .page(.title): set(1, 0.03, words: (30, 390, 236), figure: (520, 740, 90, 0.50))
        case .page(.add): set(0.90, -0.10, words: (30, 340, 196), figure: (540, 720, 120, 0.50))
        case .page(.select): set(0.92, 0.06, words: (30, 420, 176), figure: (550, 710, 120, 0.50))
        case .page(.type): set(0.62, 0.05, words: (30, 790, 76), figure: (200, 600, 90, 0.28))
        case .page(.short): set(0.72, 0.05, words: (30, 350, 196), figure: (420, 780, 84, 0.72))
        case .page(.settings): set(0.82, -0.02, words: (30, 420, 196), figure: (450, 780, 84, 0.60))
        case .corner:
            set(0.62, 0, words: (30, 390, 236), figure: (520, 740, 90, 0.50))
            shape.energy = look.isDark ? 0.66 : 0.27
            shape.hill = Point(Float(place.screen.width - place.left) / 520 - 0.02, look.isDark ? 0 : 0.45)
            sink()
            shape.corner = corner
        case .gone:
            set(0, 0, words: (30, 390, 236), figure: (520, 740, 90, 0.50))
            shape.energy = look.isDark ? -0.4 : -0.5
            sink()
        }
        return shape
    }

    // MARK: The picture

    /// When the light of the opening has gone down to what stays.
    private static let surge = 5.3

    /// The pictures to lay together. There are two only while one fades into the other. The threads shine on
    /// the light, so it asks for theirs.
    func frames(with threads: Frame?) -> [Frame] {
        if moves { return [frame(now, threads, weight: 1)] }
        let share = share
        return [(from, 1 - share), (to, share)].filter { $0.1 > 0 }.map { frame($0.0, threads, weight: $0.1) }
    }

    private func frame(_ shape: Shape, _ threads: Frame?, weight: Float) -> Frame {
        var frame = look.frame
        frame.time = Float(drift)
        frame.energy = shape.energy
        frame.hill = shape.hill
        frame.body = (shape.words, shape.figure, shape.corner)
        frame.veil = shape.veil
        // At first it wells up far over what stays.
        let surge = moves ? Float(Ease.both(time / 2.3) * (1 - Ease.both((time - 2.1) / (Self.surge - 2.1)))) : 0
        frame.rise = max(shape.edge, surge)
        frame.weight = weight
        frame.place = Frame.Color(Float(place.left), Float(place.lift), 0, 0)
        frame.glow = threads?.glow ?? 0
        frame.light = threads?.light ?? frame.light
        return frame
    }
}
