import simd

/// What the thread and the ground do over time. It knows nothing of views and of clocks: somebody says
/// how much time has gone by, and asks for the picture.
@MainActor
final class Loom {
    /// Where the moments of the opening are, in seconds after the window has begun to rise.
    enum Opening {
        static let keys = 1.7
        static let presses = [2.5, 2.84, 3.13, 3.50, 3.80, 4.18]
        static let weave = 4.8
        static let words = weave + 2.2
        static let button = weave + 3.1
        static let end = weave + 4.5
    }
    static let word = Array("sururi")
    static let row: Float = 448
    /// How long the thread takes from one figure to the next.
    static let runTime = 3.3

    private enum Act { case opening, run(from: Figure, to: Figure, backwards: Bool), shrink, rest }

    var look: WelcomeLook
    /// False if the person wants less movement: then everything is where it ends up.
    var moves: Bool
    private(set) var figure = Figure.mark
    private(set) var plucks: [Pluck] = []
    private var act = Act.opening
    /// Seconds in the act.
    private(set) var time = 0.0
    /// How fast the act goes. More than 1 if the person does not want to wait.
    private var haste = 1.0
    /// What the ground and the threads drift by. It comes to rest when nothing happens for a while.
    private var drift = 3.0
    private var quiet = 0.0
    private var next: [Figure] = []
    /// For the lights that go out and on without movement.
    private var fade = 1.0

    let painter: Painter
    private var tracks: [PaintedTrack] = []

    /// It begins with the opening, or, with a `figure`, with that one.
    init(_ painter: Painter, _ look: WelcomeLook, moves: Bool = true, figure: Figure? = nil) {
        self.painter = painter
        self.look = look
        self.moves = moves
        if let figure {
            settle(on: figure)
            return
        }
        tracks = Self.word.indices.compactMap { PaintedTrack(Self.track(from: $0), painter) }
        if !moves { rest() }
    }

    static func key(_ i: Int) -> Point { Point(410 + (Float(i) - 2.5) * 68, row) }

    // While it is woven, the mark is smaller and in the middle.
    private static let small: Float = 0.82
    private static let markCentre = Figure.markOrigin + Figure.markSide * Point(0.5, 0.48)
    private static let middle = Point(410, 178) - markCentre
    /// A place of the window, seen from the mark while it is small.
    private static func inside(_ p: Point) -> Point { markCentre + (p - markCentre - middle) / small }

    /// Over the keys to the right, in a wide bow up and back, and from below to where the mark starts. All
    /// keys share the way from where theirs has come up to it.
    private static func way(from i: Int) -> [(at: Point, towards: Point)] {
        let key = key(i) - Point(0, 27), y: Float = 378
        let places: [(Point, Point)] = [
            (key, Point(0, -26)), (Point(key.x + 60, y), Point(20, 0)), (Point(700, y), Point(20, 0)),
            (Point(742, y - 42), Point(0, -23)), (Point(700, y - 84), Point(-23, 0)), (Point(560, 306), Point(-46, 0)),
        ]
        return places.map { (inside($0.0), $0.1 / small) }
    }
    private static func track(from i: Int) -> Track { Track(way(from: i), to: Figure.mark.stroke, into: 40) }

    // MARK: What happens

    var isOpening: Bool { if case .opening = act { true } else { false } }
    var isResting: Bool { if case .rest = act { next.isEmpty } else { false } }
    /// Nothing changes any more until something happens.
    var isStill: Bool { isResting && (flow <= 0 || !moves) && plucks.isEmpty && fade >= 1 }
    /// Whether the only movement is a slow one.
    var isCalm: Bool { isResting && plucks.isEmpty && fade >= 1 }

    /// The rest of the opening goes by quickly.
    func skipOpening() {
        guard isOpening else { return }
        haste = max(haste, (Opening.end - time) / 0.7)
    }

    /// Lets the thread run on to `figure`. If it is still on its way, it hurries first.
    func go(to figure: Figure) {
        wake()
        guard moves else {
            if figure != self.figure { fade = 0 }
            self.figure = figure
            return settle(on: figure)
        }
        // Into the menu bar goes the mark itself, so it is drawn once more.
        if figure == .menu, (next.last ?? self.figure) != .mark { next.append(.mark) }
        next.append(figure)
        if case .rest = act { start() } else { haste = max(haste, 5) }
    }

    func pluck(at place: Point, force: Float = 1) {
        wake()
        if moves { plucks.append(Pluck(at: place, since: 0, force: force)) }
    }

    func wake() { quiet = 0 }

    func advance(by seconds: Double) {
        guard moves else {
            fade = min(1, fade + seconds / 0.5)
            return
        }
        quiet += isResting ? seconds : 0
        drift += seconds * flow
        plucks = plucks.map { Pluck(at: $0.at, since: $0.since + Float(seconds), force: $0.force) }.filter { $0.since < 4 }
        let before = time
        time += seconds * haste
        switch act {
        case .opening:
            for (i, press) in Opening.presses.enumerated() where before < press && time >= press { pluck(at: Self.key(i)) }
            if time >= Opening.end { rest() }
        case .run(_, let to, let backwards):
            if time >= Self.runTime {
                figure = to
                isAtStart = backwards
                act = .rest
                haste = 1
                if !next.isEmpty { start() }
            }
        case .shrink:
            if time >= Self.shrinkTime {
                (figure, isAtStart, act, haste) = (.menu, false, .rest, 1)
                tracks.removeFirst()
                if !next.isEmpty { start() }
            }
        case .rest: break
        }
    }

    /// From 1 down to 0 while nothing happens.
    var flow: Double { 1 - Ease.both((quiet - 14) / 6) }

    private func rest() {
        time = Opening.end
        act = .rest
        haste = 1
        if !next.isEmpty { start() }
    }

    private func start() {
        let to = next.removeFirst()
        guard to != figure else { return next.isEmpty ? () : start() }
        if figure == .mark, to == .menu, let mark = PaintedTrack(Self.track(from: 2), painter), let menu = PaintedTrack(Self.menu, painter) {
            (tracks, act, time, haste) = ([mark, menu], .shrink, 0, next.isEmpty ? 1 : 5)
            return
        }
        let backwards = isBefore(to, figure)
        let (from, end) = backwards ? (to, figure) : (figure, to)
        guard let track = PaintedTrack(Track(from: from.stroke, to: end.stroke), painter) else { return settle(on: to) }
        tracks = [track]
        act = .run(from: figure, to: to, backwards: backwards)
        time = 0
        haste = next.isEmpty ? 1 : next == [.menu] ? 1.35 : 5
    }

    private func isBefore(_ a: Figure, _ b: Figure) -> Bool {
        (Figure.allCases.firstIndex(of: a) ?? 0) < (Figure.allCases.firstIndex(of: b) ?? 0)
    }

    private func settle(on figure: Figure) {
        isAtStart = false
        self.figure = figure
        act = .rest
        if figure != .mark, let track = PaintedTrack(Track(from: Figure.under.stroke, to: figure.stroke), painter) { tracks = [track] }
        if figure == .mark, let track = PaintedTrack(Self.track(from: 2), painter) { tracks = [track] }
    }

    // MARK: The picture

    func picture() -> Drawing {
        var picture = Drawing(frame: look.frame)
        picture.frame.time = Float(drift)
        picture.plucks = plucks
        switch act {
        case .opening: draw(opening: time, &picture)
        case .run(let from, let to, let backwards): draw(from, to, backwards, &picture)
        case .shrink: draw(shrink: time, &picture)
        case .rest:
            ground(figure, figure, 1, &picture)
            var strand = Strand()
            if let track = tracks.last {
                strand.total = track.track.length
                // Going back ends at the start of the track.
                let isFirst = track.track.leaves > 0 && isAtStart
                strand.head = isFirst ? track.track.leaves : track.track.length
                strand.tail = isFirst ? 0 : track.track.enters
                strand.settled = 1
                strand.flat = 1
                strand.alpha = Float(fade)
                picture.strands = [(strand, track)]
            }
        }
        return picture
    }

    /// Whether the last run went backwards, so that the figure is the first one of its track.
    private var isAtStart = false

    /// The lines lie around the figure, and around the line that is written on.
    private func mesh(of figure: Figure) -> (Frame.Color, lines: Float) {
        switch figure {
        case .paper: (Frame.Color(410, 316, 330, 74), 0.9)
        case .short: (Frame.Color(600, 214, 170, 120), 0.35)
        case .menu: (Frame.Color(540, 230, 150, 130), 0.35)
        case .under, .plus: (Frame.Color(Figure.plusButton.x, Figure.plusButton.y, 100, 60), 0)
        default: (Frame.Color(626, 208, 170, 130), 0.55)
        }
    }

    private func ground(_ from: Figure, _ to: Figure, _ share: Float, _ picture: inout Drawing) {
        let a = mesh(of: from), b = mesh(of: to)
        picture.frame.mesh = a.0 + (b.0 - a.0) * share
        picture.frame.lines = simd_mix(a.lines, b.lines, share) * (look.isDark ? 0.16 : 0.24)
    }

    private func draw(_ from: Figure, _ to: Figure, _ backwards: Bool, _ picture: inout Drawing) {
        let t = backwards ? Self.runTime - time : time
        ground(from, to, Float(Ease.both(time / Self.runTime)), &picture)
        guard let track = tracks.first else { return }
        var strand = Strand()
        strand.total = track.track.length
        strand.head = simd_mix(track.track.leaves, track.track.length, Float(Ease.both((t - 0.1) / 2.6)))
        strand.tail = simd_mix(0, track.track.enters, Float(Ease.both((t - 0.35) / 2.5)))
        let free = Ease.both(t / 0.8) * (1 - Ease.both((t - 1.9) / 0.9))
        strand.settled = Float(1 - free)
        strand.flat = Float(1 - Ease.both((t - 0.1) / 0.7) * (1 - Ease.both((t - 2.4) / 0.9)))
        picture.frame.bloom = (1 - strand.flat) * 0.8
        picture.strands = [(strand, track)]
    }

    private static let shrinkTime = 3.0
    private static let menu = Track(from: Figure.under.stroke, to: Figure.menu.stroke)

    /// The mark goes up to the menu bar and becomes as small as it is there. It draws the thread behind it,
    /// which closes the ring around it.
    private func draw(shrink t: Double, _ picture: inout Drawing) {
        ground(.mark, .menu, Float(Ease.both(t / Self.shrinkTime)), &picture)
        guard tracks.count == 2 else { return }
        let (mark, menu) = (tracks[0], tracks[1]), start = menu.track.enters, way = Figure.menuWay
        var thread = Strand()
        thread.total = menu.track.length
        thread.tail = start
        let far = way * Float(Ease.both((t - 0.45) / 1.75))
        thread.head = start + far + (menu.track.length - start - way) * Float(Ease.both((t - 1.95) / 1.05))
        (thread.settled, thread.flat, thread.alpha) = (1, 1, Float(Ease.both((t - 0.6) / 0.5)))

        var small = Strand()
        small.total = mark.track.length
        (small.head, small.tail) = (mark.track.length, mark.track.enters)
        (small.settled, small.flat) = (1, 1)
        small.pivot = Self.markCentre
        small.zoom = pow(Figure.iconSide / Figure.markSide, Float(Ease.both(t / 2.3)))
        let spots = menu.track.spots
        func at(_ far: Float) -> Point { spots[min(spots.count - 1, Int((start + far) / menu.track.length * Float(spots.count - 1)))].at }
        let lead = (Self.markCentre - at(0)) * Float(1 - Ease.both(t / 1.35)), last = (Figure.icon - at(way)) * Float(Ease.both((t - 1.5) / 0.8))
        small.shift = at(far) + lead + last - Self.markCentre
        // The one in the picture of the menu bar takes its place.
        small.alpha = Float(1 - Ease.both((t - 2.4) / 0.5))
        picture.strands = [(thread, menu), (small, mark)]
        picture.strokes = 2
    }

    private func draw(opening t: Double, _ picture: inout Drawing) {
        ground(.mark, .mark, 1, &picture)
        let come = Ease.both((t - Opening.weave - 0.2) / 3.2)
        // Around the keys at first, then around the mark.
        let keys = Frame.Color(410, 400, 270, 74), mark = mesh(of: .mark).0
        picture.frame.mesh = keys + (mark - keys) * Float(come)
        picture.frame.lines *= Float(Ease.out((t - 1.6) / 1.6) * (1.8 - 0.8 * come))

        let still = Float(1 - Ease.both((t - Opening.weave - 1.2) / 2.1))
        let flat = Ease.both((t - Opening.weave - 2.9) / 1.4)
        picture.frame.bloom = Float(1 - flat)
        picture.frame.glow = Float((1 - flat) * Ease.both((t - Opening.weave) / 1.5))
        picture.frame.light = Self.markCentre + Self.middle * still
        guard let first = tracks.first?.track else { return }
        // All of it is one piece of silk. Its front goes from the first key to the last while they are
        // pressed, and on into the mark, and its end follows in the same way.
        let over = min(max((t - 2.4) / 2.6, 0), 1), along: Float = 470 / Self.small
        let front = along * Float(over * over * (3 - 2 * over)) + (first.length - along) * Float(Ease.both((t - 4.3) / 3.7))
        let end = first.enters * Float(Ease.both((t - 4.5) / 3.1))
        for (i, track) in tracks.enumerated() where i < Opening.presses.count {
            let since = t - Opening.presses[i]
            guard since > 0 else { continue }
            let behind = first.length - track.track.length
            var strand = Strand()
            strand.total = track.track.length
            strand.threads = 30
            strand.thick = 0.42
            strand.sway = 22
            strand.span = Point(0, 25)
            strand.from = -1 + Float(i) / 3
            strand.to = strand.from + 1 / 3
            strand.shift = Self.middle * still
            strand.pivot = Self.markCentre
            strand.zoom = 1 + (Self.small - 1) * still
            strand.head = max(170 * Float(Ease.both((since + 0.12) / 1.3)), (front - behind) * Float(Ease.both(since / 0.9)))
            // It lets go of its key soon, or it would look like a leg.
            strand.tail = max(110 * Float(Ease.both((since - 0.45) / 1.3)), end - behind)
            strand.ragged = Point(min(150, strand.head * 0.6), min(130, strand.tail * 1.2))
            strand.settled = Float(Ease.both((t - Opening.weave - 1.9) / 1.2))
            strand.flat = Float(flat)
            picture.strands.append((strand, track))
        }

        let gone = Ease.both((t - Opening.weave - 0.5) / 1.0)
        picture.caps = Self.word.indices.compactMap { i in
            let come = Ease.out((t - Opening.keys - Double(i) * 0.06) / 0.9), since = t - Opening.presses[i]
            let alpha = come * (1 - gone)
            guard alpha > 0.002 else { return nil }
            let down = since < 0 ? 0 : since < 0.10 ? Ease.both(since / 0.10) : 1 - Ease.both((since - 0.10) / 0.45)
            return Cap(
                at: Self.key(i) + Point(0, Float(1 - come) * 22 + Float(gone) * 14), half: 29, alpha: Float(alpha),
                lit: Float(Ease.out(since / 0.25)), press: Float(down), letter: Float(i))
        }
    }
}

/// How a movement begins and ends. All of them are long and end without a bounce.
enum Ease {
    static func both(_ x: Double) -> Double {
        let t = min(max(x, 0), 1)
        return t * t * t * (t * (t * 6 - 15) + 10)
    }
    static func out(_ x: Double) -> Double {
        let left = 1 - min(max(x, 0), 1)
        return 1 - left * left * left
    }
}
