import AppKit
import Metal
import QuartzCore
import Synchronization

/// Everything of the welcome that is not a control: the light over the screen, the thread, and pictures of
/// what is on its way out. It takes no clicks and no keys.
final class WelcomeSky: NSView {
    /// How far the picture of the thread goes beyond the page at the left and the top.
    static let margin = Point(60, 40)
    static func figureSize(_ place: WelcomePlace) -> Point { Point(940, 560 + Float(place.lift)) }
    /// From the top left of the screen.
    static func figureRect(_ place: WelcomePlace) -> CGRect {
        let size = figureSize(place)
        return CGRect(x: place.left - CGFloat(margin.x), y: place.top - CGFloat(margin.y), width: CGFloat(size.x), height: CGFloat(size.y))
    }

    private let look: WelcomeLook
    private let painter: Painter?
    private var screen: WelcomeSurroundings.Screen
    private var place: WelcomePlace { screen.place }
    /// Pixels for a point of the pages.
    private var scale: CGFloat { screen.scale * screen.zoom }
    /// Holds all the others, and makes them as large as the screen wants them.
    private let all = CALayer()
    private var light: Sheet?, figure: Sheet?, small: Sheet?
    /// The same without a graphics processor.
    private let still = CALayer(), line = CAShapeLayer(), ring = CAShapeLayer()
    private var spot: Glow.Spot?
    /// The words that go. Their window has gone already, so that the keys are the person's again.
    private let held = CALayer(), heldSmall = CALayer()

    init(_ look: WelcomeLook, _ screen: WelcomeSurroundings.Screen, painter: Painter?) {
        (self.look, self.screen, self.painter) = (look, screen, painter)
        super.init(frame: NSRect(origin: .zero, size: screen.frame.size))
        let root = CALayer()
        layer = root
        wantsLayer = true
        // Not the layer of the view: AppKit turns that one over as it likes once it is in a window.
        all.isGeometryFlipped = true
        all.anchorPoint = .zero
        root.addSublayer(all)
        for layer in [still, line, ring, held, heldSmall] { all.addSublayer(layer) }
        for line in [line, ring] {
            line.fillColor = nil
            line.strokeColor = look.accent.cgColor
            line.lineCap = .round
            line.lineJoin = .round
        }
        still.magnificationFilter = .nearest
        setAccessibilityElement(false)
        lay(screen)
    }

    required init?(coder: NSCoder) { fatalError("not used") }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    /// It is another screen now, or has another size.
    func lay(_ screen: WelcomeSurroundings.Screen) {
        self.screen = screen
        setFrameSize(screen.frame.size)
        quietly {
            all.bounds = CGRect(origin: .zero, size: place.screen)
            all.setAffineTransform(CGAffineTransform(scaleX: screen.zoom, y: screen.zoom))
            for line in [line, ring] { line.contentsScale = scale }
            for sheet in [light, figure, small] { sheet?.layer.removeFromSuperlayer() }
            (light, figure, small, spot) = (nil, nil, nil, nil)
            still.frame = CGRect(origin: .zero, size: place.screen)
            guard let painter else { return }
            // The grain is as coarse as points, or as two or more of them where all is so much larger.
            let light = Sheet(painter, CGRect(origin: .zero, size: place.screen), scale: screen.zoom / screen.zoom.rounded(.down), holds: false)
            let figure = Sheet(painter, Self.figureRect(place), scale: scale, margin: Self.margin, letters: Loom.word)
            (self.light, self.figure) = (light, figure)
            all.insertSublayer(light.layer, at: 0)
            all.insertSublayer(figure.layer, above: light.layer)
        }
    }

    private func quietly(_ body: () -> Void) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        body()
        CATransaction.commit()
    }

    /// Keeps a picture of the page or of the small one while it fades.
    func hold(_ picture: CGImage?, isSmall: Bool = false) {
        let layer = isSmall ? heldSmall : held
        quietly { layer.contents = picture }
    }

    /// Draws the moment. What the graphics processor has not finished is waited for by leaving one out.
    func show(_ course: WelcomeCourse) {
        quietly {
            set(held, CGRect(origin: CGPoint(x: place.left, y: place.top), size: WelcomeStage.size), course.page)
            set(heldSmall, CGRect(origin: place.corner, size: WelcomeAside.size), course.corner)
        }
        guard let painter else { return showStill(course) }
        let threads = course.stage.loom?.picture()
        light?.draw { painter.draw(lights: course.glow.frames(with: threads?.frame), size: Point(Float(place.screen.width), Float(place.screen.height)), into: $0, $1) }
        if let figure, let threads {
            quietly { set(figure.layer, figure.rect, course.figure) }
            if course.figure.alpha > 0, let paper = figure.paper { figure.draw { painter.draw(threads, on: paper, into: $0, $1) } }
        }
        if let loom = course.small?.loom {
            if small == nil {
                let sheet = Sheet(painter, CGRect(origin: place.corner, size: WelcomeAside.size), scale: scale)
                small = sheet
                quietly { all.insertSublayer(sheet.layer, below: heldSmall) }
            }
            guard let small, let paper = small.paper else { return }
            quietly { set(small.layer, small.rect, course.corner) }
            small.draw { painter.draw(loom.picture(), on: paper, into: $0, $1) }
        } else if let small {
            small.layer.removeFromSuperlayer()
            self.small = nil
        }
    }

    private func set(_ layer: CALayer, _ rect: CGRect, _ standing: WelcomeCourse.Standing) {
        layer.frame = rect.offsetBy(dx: 0, dy: standing.below)
        layer.opacity = Float(standing.alpha)
    }

    // MARK: Without a graphics processor

    private var drawing: Task<Void, Never>?

    private func showStill(_ course: WelcomeCourse) {
        quietly {
            set(line, CGRect(origin: CGPoint(x: place.left, y: place.top), size: WelcomeStage.size), course.figure)
            set(ring, CGRect(origin: place.corner, size: WelcomeAside.size), course.corner)
            func draw(_ figure: Figure, _ layer: CAShapeLayer) {
                layer.path = figure.stroke.path
                layer.lineWidth = CGFloat(figure.stroke.brush) * 2
            }
            if spot != course.glow.spot {
                draw(course.flow.page.figure, line)
                draw(.allow, ring)
            }
            ring.isHidden = course.small?.side != .question
        }
        guard spot != course.glow.spot, let frame = course.glow.frames(with: nil).last else { return }
        spot = course.glow.spot
        drawing?.cancel()
        let size = place.screen
        // It takes a moment, and the app may be answering keys.
        drawing = Task { [weak self] in
            let picture = await Task.detached(priority: .userInitiated) { StillLight.draw(frame, size) }.value
            guard let self, !Task.isCancelled else { return }
            let fade = CATransition()
            fade.duration = 0.5
            still.add(fade, forKey: "fade")
            quietly { still.contents = picture }
        }
    }
}

/// A layer that the painter draws into.
@MainActor
private final class Sheet {
    let layer = CAMetalLayer()
    let rect: CGRect
    let paper: Painter.Paper?
    private let queue: any MTLCommandQueue
    /// Pictures that the graphics processor has not finished.
    private let waiting = Waiting()

    private final class Waiting: Sendable {
        private let number = Atomic(0)
        var count: Int { number.load(ordering: .relaxed) }
        func add(_ more: Int) { number.add(more, ordering: .relaxed) }
    }

    /// `holds` is false for the light, which needs nothing but the texture that is shown.
    init(_ painter: Painter, _ rect: CGRect, scale: CGFloat, margin: Point = .zero, letters: [Character] = [], holds: Bool = true) {
        self.rect = rect
        queue = painter.queue
        let size = Point(Float(rect.width), Float(rect.height))
        paper = holds ? Painter.Paper(painter, size: size, margin: margin, scale: Float(scale), letters: letters) : nil
        layer.device = painter.device
        layer.pixelFormat = Painter.format
        layer.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        layer.isOpaque = false
        layer.frame = rect
        layer.contentsScale = scale
        layer.drawableSize = CGSize(width: rect.width * scale, height: rect.height * scale)
        // Every pixel of the grain is to stay a square.
        if !holds { layer.magnificationFilter = .nearest }
    }

    func draw(_ body: (any MTLTexture, any MTLCommandBuffer) -> Void) {
        // Never wait here: the keys of all apps come by this thread.
        guard waiting.count < 2, let target = layer.nextDrawable(), let commands = queue.makeCommandBuffer() else { return }
        body(target.texture, commands)
        commands.present(target)
        waiting.add(1)
        commands.addCompletedHandler { [waiting] _ in waiting.add(-1) }
        commands.commit()
    }
}
