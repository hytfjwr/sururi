import CoreText
import Metal
import QuartzCore
import simd

// The next four are the same as in the shader.

/// What holds for all of a picture. Lengths are in points, and the ground is measured in 520 of them.
struct Frame {
    var size = Point(820, 520)
    var scale: Float = 2
    var time: Float = 0
    /// 1 in the dark appearance.
    var dark: Float = 0
    /// How far the colours have come up in the window.
    var energy: Float = 0
    /// How far they well up from the lower edge.
    var rise: Float = 0
    /// How much of the ground lies over the whole screen.
    var veil: Float = 0
    var hill = Point(1.5, 0.45)
    /// The middle of the light of the threads.
    var light = Point(626, 214)
    var glow: Float = 0
    var bloom: Float = 0
    /// How much the lines of the ground show.
    var lines: Float = 0
    /// How much of the light is there, while one fades into the next.
    var weight: Float = 1
    var ramp: Eight = .zero
    var silk: Six = .zero
    var line: Color = .zero
    var flat: (Color, Color) = (.zero, .zero)
    var plate: Color = .zero
    var letter: Color = .zero
    /// Where the ground is dense: the middle, half of the width, the height over the lower edge, and how
    /// dense. For the words, for the figure, and for the small page in the corner.
    var body: (Color, Color, Color) = (.zero, .zero, .zero)
    /// The middle of the faint lines, and how far they reach.
    var mesh: Color = Color(410, 260, 300, 200)
    /// In the picture of the light, the left edge of the page, how far it is over the lower edge, and at last 1 if
    /// the light hangs from the upper edge. All heights are from there then. In the picture of the figure, from
    /// the third on, how far it goes beyond the page at the left and the top.
    var place: Color = .zero

    typealias Color = SIMD4<Float>
    struct Six {
        var a, b, c, d, e, f: Color
        static let zero = Six(a: .zero, b: .zero, c: .zero, d: .zero, e: .zero, f: .zero)
    }
    struct Eight {
        var a, b, c, d, e, f, g, h: Color
        static let zero = Eight(a: .zero, b: .zero, c: .zero, d: .zero, e: .zero, f: .zero, g: .zero, h: .zero)
    }
}

/// How the threads of one track lie now.
struct Strand {
    /// What of the track they cover.
    var head: Float = 0
    var tail: Float = 0
    var total: Float = 1
    var samples: Float = 90
    /// Their part of the brush, from -1 to 1.
    var from: Float = -1
    var to: Float = 1
    var threads: Float = 30
    var thick: Float = 0.74
    var piece = Point.zero
    var shift = Point.zero
    var pivot = Point.zero
    var zoom: Float = 1
    /// From 0, drifting, to 1, gathered in the brush.
    var settled: Float = 0
    /// How far the plain stroke has taken their place.
    var flat: Float = 0
    var alpha: Float = 1
    var fan: Float = 24
    /// Where a light runs along them.
    var pulse: Float = -1000
    /// `span.x` is not 0 where the start of the track may drift too.
    var span = Point.zero
    /// How far the ends of the threads are apart, at the head and at the tail, while they drift.
    var ragged = Point(130, 130)
    /// How far they sway, and how much a sheet of them turns around itself.
    var sway: Float = 40
    var turn: Float = 0.72
}

/// A key that has been pressed, which moves the lines around it.
struct Pluck {
    var at: Point
    var since: Float
    var force: Float = 1
}

/// A key of the opening.
struct Cap {
    var at: Point
    var half: Float
    var alpha: Float
    var lit: Float
    var press: Float
    var letter: Float
    var spare: Float = 0
}

/// Everything that is to be seen at one moment.
struct Drawing {
    var frame = Frame()
    var strands: [(strand: Strand, track: PaintedTrack)] = []
    var plucks: [Pluck] = []
    var caps: [Cap] = []
    /// How many of the last strands have a plain stroke of their own. Those of the opening share one.
    var strokes = 1
}

/// A track in the memory of the graphics processor.
final class PaintedTrack {
    let buffer: any MTLBuffer
    let count: UInt32
    let track: Track

    init?(_ track: Track, _ painter: Painter) {
        let length = track.spots.count * MemoryLayout<Spot>.stride
        guard let buffer = painter.device.makeBuffer(bytes: track.spots, length: length, options: .storageModeShared) else { return nil }
        self.buffer = buffer
        self.track = track
        count = UInt32(track.spots.count)
    }
}

/// Draws the pictures. There is one for all of the welcome, as long as it is open.
final class Painter: @unchecked Sendable {
    let device: any MTLDevice
    let queue: any MTLCommandQueue
    private let ground, thread, softThread, stroke, line, cap, blur, halo: any MTLRenderPipelineState

    static let format = MTLPixelFormat.bgra8Unorm
    private static let soft = MTLPixelFormat.rgba16Float

    /// Nil on a Mac without a graphics processor that can do it. It takes a moment, so it belongs on
    /// another thread.
    init?() {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue(),
              let library = try? device.makeLibrary(source: Shader.source, options: nil) else { return nil }
        func pipeline(_ vertex: String, _ fragment: String, _ format: MTLPixelFormat = Painter.format, blends: Bool = true, adds: Bool = false) -> (any MTLRenderPipelineState)? {
            let state = MTLRenderPipelineDescriptor()
            state.vertexFunction = library.makeFunction(name: vertex)
            state.fragmentFunction = library.makeFunction(name: fragment)
            guard let color = state.colorAttachments[0] else { return nil }
            color.pixelFormat = format
            color.isBlendingEnabled = blends
            color.sourceRGBBlendFactor = .one
            color.destinationRGBBlendFactor = adds ? .one : .oneMinusSourceAlpha
            color.sourceAlphaBlendFactor = .one
            color.destinationAlphaBlendFactor = adds ? .one : .oneMinusSourceAlpha
            return try? device.makeRenderPipelineState(descriptor: state)
        }
        guard let ground = pipeline("wholeVertex", "groundFragment", adds: true),
              let thread = pipeline("threadVertex", "threadFragment"),
              let softThread = pipeline("threadVertex", "threadFragment", Self.soft),
              let stroke = pipeline("strokeVertex", "strokeFragment"),
              let line = pipeline("lineVertex", "lineFragment"),
              let cap = pipeline("capVertex", "capFragment"),
              let blur = pipeline("wholeVertex", "blurFragment", Self.soft, blends: false),
              let halo = pipeline("wholeVertex", "haloFragment")
        else { return nil }
        (self.device, self.queue, self.ground, self.thread) = (device, queue, ground, thread)
        (self.softThread, self.stroke, self.line, self.cap, self.blur, self.halo) = (softThread, stroke, line, cap, blur, halo)
    }

    func texture(_ width: Int, _ height: Int, _ format: MTLPixelFormat = Painter.format, _ storage: MTLStorageMode = .private) -> (any MTLTexture)? {
        let form = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: max(1, width), height: max(1, height), mipmapped: false)
        form.usage = [.renderTarget, .shaderRead]
        form.storageMode = storage
        return device.makeTexture(descriptor: form)
    }

    /// The textures that a view needs besides the one it shows.
    final class Paper {
        let size: Point
        let scale: Float
        /// How far it goes beyond the page at the left and at the top.
        let margin: Point
        fileprivate let soft: [any MTLTexture]
        fileprivate let letters: (any MTLTexture)?

        init?(_ painter: Painter, size: Point, margin: Point = .zero, scale: Float, letters: [Character] = []) {
            let part = scale / 4, small = scale / 16
            let soft = [part, part, small, small].compactMap {
                painter.texture(Int(size.x * $0), Int(size.y * $0), Painter.soft)
            }
            guard soft.count == 4 else { return nil }
            (self.size, self.margin, self.scale, self.soft) = (size, margin, scale, soft)
            self.letters = letters.isEmpty ? nil : Self.draw(letters, scale: CGFloat(scale), painter)
        }

        /// The letters of the keys side by side, each in a square of 60 points.
        private static func draw(_ letters: [Character], scale: CGFloat, _ painter: Painter) -> (any MTLTexture)? {
            let side = Int(60 * scale), width = side * letters.count
            let form = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .r8Unorm, width: width, height: side, mipmapped: false)
            guard let texture = painter.device.makeTexture(descriptor: form),
                  let context = CGContext(
                      data: nil, width: width, height: side, bitsPerComponent: 8, bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(),
                      bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return nil }
            let font = CTFontCreateUIFontForLanguage(.system, 25 * scale, nil) ?? CTFontCreateWithName("Helvetica" as CFString, 25 * scale, nil)
            for (i, letter) in letters.enumerated() {
                let text = NSAttributedString(string: String(letter), attributes: [
                    kCTFontAttributeName as NSAttributedString.Key: font,
                    kCTForegroundColorAttributeName as NSAttributedString.Key: CGColor(gray: 1, alpha: 1),
                ])
                let line = CTLineCreateWithAttributedString(text)
                let wide = CTLineGetTypographicBounds(line, nil, nil, nil)
                context.textPosition = CGPoint(x: CGFloat(side) * (CGFloat(i) + 0.5) - wide / 2, y: CGFloat(side) / 2 - CTFontGetXHeight(font) / 2 - scale)
                CTLineDraw(line, context)
            }
            guard let bytes = context.data else { return nil }
            texture.replace(region: MTLRegionMake2D(0, 0, width, side), mipmapLevel: 0, withBytes: bytes, bytesPerRow: width)
            return texture
        }
    }

    // MARK: Drawing

    /// The light, as large as the screen. Its grain is as coarse as points, so it needs only one pixel for
    /// each. Where one fades into another, their weights add up to one.
    func draw(lights: [Frame], size: Point, into target: any MTLTexture, _ commands: any MTLCommandBuffer) {
        pass(commands, target) { encoder in
            encoder.setRenderPipelineState(ground)
            for frame in lights {
                var frame = frame
                frame.size = size
                frame.scale = 1
                encoder.setFragmentBytes(&frame, length: MemoryLayout<Frame>.stride, index: 0)
                encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            }
        }
    }

    /// The thread and the keys, with nothing behind them.
    func draw(_ picture: Drawing, on paper: Paper, into target: any MTLTexture, _ commands: any MTLCommandBuffer) {
        var frame = picture.frame
        frame.size = paper.size
        frame.scale = paper.scale
        frame.place.z = paper.margin.x
        frame.place.w = paper.margin.y
        let hasLight = frame.bloom > 0.004 && !picture.strands.isEmpty
        if hasLight { spreadLight(picture, frame, paper, commands) }
        pass(commands, target) { encoder in
            encoder.setVertexBytes(&frame, length: MemoryLayout<Frame>.stride, index: 0)
            encoder.setFragmentBytes(&frame, length: MemoryLayout<Frame>.stride, index: 0)
            if frame.lines > 0.002 { drawLines(picture, encoder) }
            if hasLight {
                encoder.setRenderPipelineState(halo)
                encoder.setFragmentTexture(paper.soft[0], index: 0)
                encoder.setFragmentTexture(paper.soft[3], index: 1)
                encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            }
            drawThreads(picture, encoder, thread)
            drawStrokes(picture, encoder)
            if let letters = paper.letters, !picture.caps.isEmpty {
                encoder.setRenderPipelineState(cap)
                encoder.setVertexBytes(picture.caps, length: picture.caps.count * MemoryLayout<Cap>.stride, index: 1)
                encoder.setFragmentTexture(letters, index: 0)
                encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: picture.caps.count)
            }
        }
    }

    private func pass(_ commands: any MTLCommandBuffer, _ target: any MTLTexture, _ body: (any MTLRenderCommandEncoder) -> Void) {
        let form = MTLRenderPassDescriptor()
        form.colorAttachments[0].texture = target
        form.colorAttachments[0].loadAction = .clear
        form.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        form.colorAttachments[0].storeAction = .store
        guard let encoder = commands.makeRenderCommandEncoder(descriptor: form) else { return }
        body(encoder)
        encoder.endEncoding()
    }

    private func setPlucks(_ picture: Drawing, _ encoder: any MTLRenderCommandEncoder, at index: Int) {
        var plucks = picture.plucks.suffix(24).map { $0 }
        var count = UInt32(plucks.count)
        if plucks.isEmpty { plucks = [Pluck(at: .zero, since: -1)] }
        encoder.setVertexBytes(plucks, length: plucks.count * MemoryLayout<Pluck>.stride, index: index)
        encoder.setVertexBytes(&count, length: 4, index: index + 1)
    }

    private func drawLines(_ picture: Drawing, _ encoder: any MTLRenderCommandEncoder) {
        encoder.setRenderPipelineState(line)
        setPlucks(picture, encoder, at: 1)
        encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 320, instanceCount: 24)
    }

    /// In pieces, all threads of one piece before those of the next, so that a later part of the stroke
    /// lies over an earlier one.
    private func drawThreads(_ picture: Drawing, _ encoder: any MTLRenderCommandEncoder, _ state: any MTLRenderPipelineState) {
        let strands = picture.strands.filter { $0.strand.flat < 0.999 && $0.strand.alpha > 0.002 && $0.strand.head > $0.strand.tail }
        guard !strands.isEmpty else { return }
        encoder.setRenderPipelineState(state)
        // The ways in come first. What follows them is the same for all.
        var piece = -1, isOver = false
        while !isOver {
            isOver = true
            for (strand, track) in strands {
                var strand = strand
                var count = track.count
                let start = track.track.leaves > 0 ? 0 : track.track.enters - 30
                let each: Float = 46
                let from = piece < 0 ? -1000 : start + Float(piece) * each
                let to = piece < 0 ? start : from + each
                if from < strand.head + 30 { isOver = false }
                guard to > strand.tail - 30, from < strand.head + 30, to > from else { continue }
                strand.piece = Point(from, to + 0.6)
                strand.samples = piece < 0 ? 160 : 32
                encoder.setVertexBytes(&strand, length: MemoryLayout<Strand>.stride, index: 1)
                encoder.setVertexBuffer(track.buffer, offset: 0, index: 2)
                encoder.setVertexBytes(&count, length: 4, index: 3)
                encoder.setFragmentBytes(&strand, length: MemoryLayout<Strand>.stride, index: 1)
                encoder.drawPrimitives(
                    type: .triangleStrip, vertexStart: 0, vertexCount: Int(strand.samples) * 2, instanceCount: Int(strand.threads))
            }
            piece += 1
        }
    }

    private func drawStrokes(_ picture: Drawing, _ encoder: any MTLRenderCommandEncoder) {
        for (strand, track) in picture.strands.suffix(picture.strokes) where strand.flat > 0.001 && strand.head > strand.tail {
            var strand = strand, count = track.count
            strand.samples = min(1600, (strand.head - strand.tail) / 0.8 + 40)
            encoder.setRenderPipelineState(stroke)
            encoder.setVertexBytes(&strand, length: MemoryLayout<Strand>.stride, index: 1)
            encoder.setVertexBuffer(track.buffer, offset: 0, index: 2)
            encoder.setVertexBytes(&count, length: 4, index: 3)
            setPlucks(picture, encoder, at: 4)
            encoder.setFragmentBytes(&strand, length: MemoryLayout<Strand>.stride, index: 1)
            encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: Int(strand.samples) * 2)
        }
    }

    /// The threads again, small and blurred.
    private func spreadLight(_ picture: Drawing, _ frame: Frame, _ paper: Paper, _ commands: any MTLCommandBuffer) {
        let soft = paper.soft
        var small = frame
        small.scale = paper.scale / 4
        pass(commands, soft[0]) { encoder in
            encoder.setVertexBytes(&small, length: MemoryLayout<Frame>.stride, index: 0)
            encoder.setFragmentBytes(&small, length: MemoryLayout<Frame>.stride, index: 0)
            drawThreads(picture, encoder, softThread)
        }
        func spread(_ from: Int, _ to: Int, _ x: Float, _ y: Float) {
            pass(commands, soft[to]) { encoder in
                var step = Point(x / Float(soft[from].width), y / Float(soft[from].height))
                encoder.setRenderPipelineState(blur)
                encoder.setFragmentTexture(soft[from], index: 0)
                encoder.setFragmentBytes(&step, length: MemoryLayout<Point>.stride, index: 0)
                encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            }
        }
        for _ in 0..<2 {
            spread(0, 1, 1, 0)
            spread(1, 0, 0, 1)
        }
        spread(0, 2, 2, 0)
        spread(2, 3, 0, 1)
        for _ in 0..<2 {
            spread(3, 2, 1, 0)
            spread(2, 3, 0, 1)
        }
    }
}
