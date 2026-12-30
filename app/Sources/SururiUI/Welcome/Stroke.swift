import CoreGraphics
import simd

typealias Point = SIMD2<Float>

/// One line that a brush follows without being lifted, as points close to each other. The thread of the
/// welcome runs along it.
struct Stroke {
    var points: [Point]
    /// Half of the width of the brush.
    var brush: Float

    /// Takes the `d` of an SVG path of one part, with only M, L and C, all absolute.
    init(_ path: String, brush: Float, scale: Float = 1, at origin: Point = .zero) {
        var points: [Point] = []
        var numbers = path.split(separator: " ").makeIterator()
        func number() -> Float { numbers.next().flatMap { Float($0.drop(while: \.isLetter)) } ?? 0 }
        func point(_ x: Float) -> Point { Point(x, number()) * scale + origin }
        while let word = numbers.next() {
            let first = point(Float(word.drop(while: \.isLetter)) ?? 0)
            if word.hasPrefix("C") {
                let second = point(number())
                let end = point(number())
                points += Self.curve(points[points.count - 1], first, second, end).dropFirst()
            } else {
                points.append(first)
            }
        }
        self.points = points
        self.brush = brush
    }

    static func curve(_ a: Point, _ b: Point, _ c: Point, _ d: Point, _ count: Int = 40) -> [Point] {
        (0...count).map { k in
            let t = Float(k) / Float(count), m = 1 - t
            let start = m * m * m * a + 3 * m * m * t * b
            return start + 3 * m * t * t * c + t * t * t * d
        }
    }

    static func length(_ points: some Collection<Point>) -> Float {
        zip(points, points.dropFirst()).reduce(0) { $0 + simd_distance($1.0, $1.1) }
    }

    var length: Float { Self.length(points) }

    /// The directions at the start and at the end.
    var ends: (start: Point, end: Point) {
        (simd_normalize(points[1] - points[0]), simd_normalize(points[points.count - 1] - points[points.count - 2]))
    }

    /// For a drawing without a graphics processor.
    var path: CGPath {
        let path = CGMutablePath()
        path.addLines(between: points.map { CGPoint(x: Double($0.x), y: Double($0.y)) })
        return path
    }
}

/// A point of a track, as the shader reads it.
struct Spot {
    var at: Point
    /// How far a thread may go to either side before it would cross itself in the bend.
    var left, right: Float16
    /// How dark it is there while a later part of the stroke lies over this one.
    var shade: Float16
    var brush: Float16
    /// From 0, where the threads drift, to 1, where they keep to the brush.
    var hold: Float16
    var spare: Float16 = 0
}

/// The way of the thread from one figure to the next, or from a key to the first one.
struct Track {
    var spots: [Spot]
    var length: Float
    /// Where the first figure ends, if the way begins with one, and where the second one starts.
    var leaves: Float
    var enters: Float

    /// From figure to figure. The way between them swings.
    init(from: Stroke, to: Stroke) {
        let start = from.points[from.points.count - 1], leaves = from.ends.end, enters = to.ends.start
        let run = Self.straight(to, 2.2), far = simd_distance(start, run)
        var way: [Point]
        if run.x < 60 {
            // At the left edge of the page there is no room to swing. The thread comes over the line or under it,
            // and goes round in half a circle to where the line starts.
            let bow: Float = 44, side: Float = start.y + leaves.y * 100 < run.y ? -1 : 1
            let edge = run + Point(0, side * 2 * bow), turn = run + Point(-bow, side * bow)
            let reach = far * 0.4, round = bow * 0.552, up = Point(0, side * round)
            way = Stroke.curve(start, start + leaves * reach, edge + Point(reach, 0), edge, 120)
            way += Stroke.curve(edge, edge - Point(round, 0), turn + up, turn).dropFirst()
            way += Stroke.curve(turn, turn - up, run - enters * round, run).dropFirst()
        } else {
            let swing = max(150, far * 0.75)
            way = Stroke.curve(start, start + leaves * swing, run - enters * swing, run, 120)
        }
        self.init(from.points, brush: from.brush, way, to)
    }

    /// Through the open, along `way`, and into the figure. The directions at the points of the way are given
    /// with them, as long as the curve is to keep to them.
    init(_ way: [(at: Point, towards: Point)], to: Stroke, into: Float = 70) {
        let end = Self.straight(to, 2.2)
        var points: [Point] = []
        let all = way + [(end, to.ends.start * into)]
        for (a, b) in zip(all, all.dropFirst()) {
            points += Stroke.curve(a.at, a.at + a.towards, b.at - b.towards, b.at, 60).dropFirst(points.isEmpty ? 0 : 1)
        }
        self.init([], brush: to.brush, points, to)
    }

    /// The way ends in a straight piece, or the round end of the brush would not fit to what follows.
    private static func straight(_ to: Stroke, _ brushes: Float) -> Point { to.points[0] - to.ends.start * (to.brush * brushes) }

    private init(_ first: [Point], brush: Float, _ way: [Point], _ to: Stroke) {
        leaves = Stroke.length(first)
        let points = first + way.dropFirst(first.isEmpty ? 0 : 1)
        enters = Stroke.length(points) + simd_distance(way[way.count - 1], to.points[0])
        let whole = points + to.points
        length = Stroke.length(whole)
        let count = min(4000, Int(length / 0.9) + 2)
        let (leaves, enters, length) = (leaves, enters, length)
        let path = Self.even(whole, length, count)
        let step = length / Float(count - 1)
        let (left, right) = Self.room(path, step)
        let shade = Self.shade(path, step, from: enters, brush: to.brush)
        let near = min(110, (enters - leaves) * 0.28)
        spots = path.indices.map { i in
            let d = Float(i) * step
            let along = simd_smoothstep(leaves, enters, d)
            let into = simd_smoothstep(enters - near, enters + 20, d)
            let out = first.isEmpty ? 0 : 1 - simd_smoothstep(leaves - 20, leaves + 110, d)
            return Spot(
                at: path[i], left: Float16(left[i]), right: Float16(right[i]), shade: Float16(shade[i]),
                brush: Float16(brush + (to.brush - brush) * along), hold: Float16(max(into, out)))
        }
    }

    /// The same line with points at equal distances.
    private static func even(_ points: [Point], _ length: Float, _ count: Int) -> [Point] {
        var out: [Point] = []
        out.reserveCapacity(count)
        var i = 0
        var done: Float = 0
        var part = simd_distance(points[0], points[1])
        for k in 0..<count {
            let want = length * Float(k) / Float(count - 1)
            while i < points.count - 2, done + part < want {
                done += part
                i += 1
                part = simd_distance(points[i], points[i + 1])
            }
            out.append(simd_mix(points[i], points[i + 1], Point(repeating: part > 0 ? min(1, (want - done) / part) : 0)))
        }
        return out
    }

    /// The radius of the largest circle that touches the line at a point and has no other part of the same
    /// bend in it, for both sides.
    private static func room(_ path: [Point], _ step: Float) -> ([Float], [Float]) {
        let reach = Int(60 / step), last = path.count - 1, stride = 3
        var left = [Float](repeating: 400, count: path.count), right = left
        for i in path.indices {
            let t = simd_normalize(path[min(i + 2, last)] - path[max(i - 2, 0)] + Point(1e-6, 0)), n = Point(-t.y, t.x)
            for j in Swift.stride(from: max(0, i - reach), through: min(last, i + reach), by: stride) where abs(i - j) > 3 {
                let way = path[j] - path[i], side = simd_dot(n, way), radius = simd_length_squared(way) / (2 * abs(side) + 1e-6)
                if side > 0 { left[i] = min(left[i], radius) } else { right[i] = min(right[i], radius) }
            }
        }
        return (smooth(left, step), smooth(right, step))
    }

    private static func smooth(_ values: [Float], _ step: Float) -> [Float] {
        let reach = Int(5 / step) + 1
        func around(_ i: Int) -> Range<Int> { max(0, i - reach)..<min(values.count, i + reach + 1) }
        let low = values.indices.map { i in values[around(i)].min() ?? 400 }
        return low.indices.map { i in low[around(i)].reduce(0, +) / Float(around(i).count) }
    }

    private static func shade(_ path: [Point], _ step: Float, from: Float, brush: Float) -> [Float] {
        let apart = Int(90 / step)
        return path.indices.map { i in
            guard Float(i) * step > from else { return 0 }
            var near = Float.infinity
            for j in stride(from: i + apart, to: path.count, by: 3) { near = min(near, simd_distance(path[i], path[j])) }
            let x = max(0, 1 - near / (3.1 * brush))
            return min(1, 1.5 * x * x * (3 - 2 * x))
        }
    }
}
