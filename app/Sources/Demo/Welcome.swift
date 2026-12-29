// Draws the welcome window without showing it: pictures of its pages, and a film of the whole on a made-up
// desk. `Demo <folder> film|pages|scene dark|light …`
import AppKit
import AVFoundation
import Metal
import SururiCore
import SururiStore
@testable import SururiUI

/// A canvas without a window, for the figure or for the light.
@MainActor
final class Still {
    let painter: Painter
    private let paper: Painter.Paper?
    private let size: Point
    private let target: any MTLTexture
    private let width: Int, height: Int

    /// With letters or a margin it is for the figure, at two pixels for a point.
    init(figure painter: Painter, _ size: Point, margin: Point, letters: [Character] = []) throws {
        self.painter = painter
        self.size = size
        (width, height) = (Int(size.x * 2), Int(size.y * 2))
        guard let paper = Painter.Paper(painter, size: size, margin: margin, scale: 2, letters: letters),
              let target = painter.texture(width, height, Painter.format, .shared) else { throw Movie.Failure(what: "no canvas") }
        (self.paper, self.target) = (paper, target)
    }

    init(light painter: Painter, _ size: CGSize) throws {
        self.painter = painter
        self.size = Point(Float(size.width), Float(size.height))
        (width, height) = (Int(size.width), Int(size.height))
        guard let target = painter.texture(width, height, Painter.format, .shared) else { throw Movie.Failure(what: "no canvas") }
        (paper, self.target) = (nil, target)
    }

    func draw(_ drawing: Drawing) throws -> CGImage {
        guard let commands = painter.queue.makeCommandBuffer() else { throw Movie.Failure(what: "no commands") }
        if let paper { painter.draw(drawing, on: paper, into: target, commands) } else { painter.draw(light: drawing.frame, size: size, into: target, commands) }
        commands.commit()
        commands.waitUntilCompleted()
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        target.getBytes(&bytes, bytesPerRow: width * 4, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
        guard let colors = CGColorSpace(name: CGColorSpace.sRGB), let provider = CGDataProvider(data: Data(bytes) as CFData),
              let image = CGImage(
                  width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4, space: colors,
                  bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue),
                  provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
        else { throw Movie.Failure(what: "no picture") }
        return image
    }
}

@MainActor
final class MadeUpHost: WelcomeHost {
    var source = InputSourceState.absent { didSet { onSourceChange?() } }
    var onSourceChange: (() -> Void)?
    func addSource() {}
    func openSystemSettings() {}
    func selectSource() { source = .selected }
    func openSettings(_ part: WelcomeSettingsPart) {}
}

/// The window of choices, as a view in the picture.
@MainActor
private final class DrawnChoices: ChoiceWindow {
    var onPick: (Int) -> Void = { _ in }
    let view = CandidateView()
    let window: Floating
    /// The place of the content in the window that is never shown.
    var size = WelcomeStage.size

    init() {
        window = Floating(view, radius: CandidateView.Metrics.radius)
        window.isHidden = true
    }

    func show(_ choices: Panel, at place: TextPlace, level: Int) {
        guard let (content, _) = CandidateWindow.content(choices) else { return hide() }
        let size = view.show(content)
        let screen = NSRect(x: -400, y: -400, width: 2000, height: 1400)
        let frame = CandidateWindow.frame(size, text: view.textStart, place.rect, screen, CandidateWindow.side(place, screen))
        window.place(NSRect(x: frame.minX, y: self.size.height - frame.maxY, width: frame.width, height: frame.height))
        window.isHidden = false
    }

    func hide() { window.isHidden = true }
}

/// What the window needs besides the host: the engine with an empty history in a folder of its own.
@MainActor
private func makeMethod(_ choices: DrawnChoices) throws -> InputMethod {
    let build = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../../build").standardizedFileURL
    let place = FileManager.default.temporaryDirectory.appending(path: "sururi-welcome-\(getpid())", directoryHint: .isDirectory)
    guard let defaults = UserDefaults(suiteName: "sururi-welcome-\(getpid())") else { throw Movie.Failure(what: "no settings") }
    let store = HistoryStore(directory: place, keys: OneKey(), seed: [], now: { 1_800_000_000 })
    store.start()
    return InputMethod(
        try DictionaryFile(build.appending(path: "sururi.dic")), store, Preferences(defaults), choices: choices, isSecure: { false }, front: { nil })
}

/// The pages without a screen.
@MainActor
private final class Rehearsal {
    let host = MadeUpHost()
    let choices = DrawnChoices()
    let flow: WelcomeFlow
    let stage: WelcomeStage
    /// The text field wants one.
    private let window: NSWindow

    init(_ painter: Painter, _ look: WelcomeLook, moves: Bool) throws {
        flow = WelcomeFlow(host)
        stage = WelcomeStage(flow, look, try makeMethod(choices), version: "0.3.0", moves: moves, painter: painter)
        window = NSWindow(contentRect: stage.frame, styleMask: .borderless, backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: look.isDark ? .darkAqua : .aqua)
        window.backgroundColor = .clear
        window.contentView = stage
        choices.window.appearance = window.appearance
        flow.onTurn = { [stage] _ in stage.turn() }
    }

    func press(_ text: String, _ code: UInt16) throws {
        guard let sheet = stage.sheet as? TypeSheet, let event = NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, characters: text,
            charactersIgnoringModifiers: text, isARepeat: false, keyCode: code) else { throw Movie.Failure(what: "no field") }
        stage.typed(event)
        sheet.field.keyDown(with: event)
        // AppKit draws the line under it on a screen only.
        guard let storage = sheet.field.textStorage else { return }
        storage.removeAttribute(.underlineStyle, range: NSRange(location: 0, length: storage.length))
        let marked = sheet.field.markedRange()
        if marked.location != NSNotFound { storage.addAttribute(.underlineStyle, value: 1, range: marked) }
    }
}

@MainActor
private func picture(of view: NSView) throws -> CGImage {
    func redraw(_ view: NSView) {
        view.needsDisplay = true
        view.subviews.forEach(redraw)
    }
    redraw(view)
    return try Movie.draw(view)
}

@MainActor
func canvas(_ width: Int, _ height: Int) throws -> CGContext {
    guard let colors = CGColorSpace(name: CGColorSpace.sRGB), let context = CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: colors,
        bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
    else { throw Movie.Failure(what: "no picture") }
    return context
}

/// What happens on the made-up screen, from the empty desktop to the end.
@MainActor
private final class Desk {
    private let painter: Painter
    private let look: WelcomeLook
    private let desk: MadeUpDesk
    private let show: Rehearsal
    private let glow: Glow
    let place: WelcomePlace
    private let light, figure, smallFigure: Still
    private static let margin = Point(60, 40)
    private var small: WelcomeAside?
    private var time = 0.0
    /// How far the page has gone, and that in the corner.
    private var away = 0.0, near = 0.0
    private var isAway = false, isClosing = false
    /// The words wait until the light is where they stand.
    private var wait = 0.0, ended = 0.0
    private var pointer = CGPoint(x: 1500, y: 700), goal = CGPoint(x: 1500, y: 700), from = CGPoint(x: 1500, y: 700), moved = -10.0
    private var pressedAt = -10.0, allowed: Double?, pressed = 0.0
    private static let question = CGPoint(x: 640, y: 372)

    init(_ painter: Painter, _ look: WelcomeLook, _ manner: WelcomeManner, moves: Bool = true) throws {
        (self.painter, self.look) = (painter, look)
        place = WelcomePlace(screen: MadeUpDesk.size, lift: MadeUpDesk.dock)
        desk = try MadeUpDesk(isDark: look.isDark)
        show = try Rehearsal(painter, look, moves: moves)
        glow = Glow(look, manner, place, moves: moves)
        light = try Still(light: painter, MadeUpDesk.size)
        figure = try Still(figure: painter, Point(940, 560 + Float(MadeUpDesk.dock)), margin: Self.margin, letters: Loom.word)
        smallFigure = try Still(figure: painter, Point(340, 256), margin: .zero)
        let flow = show.flow
        flow.onTurn = { [weak self] page in
            self?.show.stage.turn()
            // On the way back from the corner it is further.
            self?.glow.go(to: .page(page), over: (self?.wait ?? 0) > 0 ? 2.0 : 2.4)
        }
        flow.onWait = { [weak self] in self?.step($0) }
        flow.onEnd = { [weak self] in self?.end() }
    }

    private func step(_ isAway: Bool) {
        self.isAway = isAway
        if isAway {
            pressed = time
            small = WelcomeAside(.question, look, moves: true, painter: painter, onBack: {}, onOpen: {}, onClose: {})
            glow.go(to: .corner, over: 2.4)
            wait = 1.1
        } else {
            wait = 1.0
            glow.go(to: .page(show.flow.page), over: 2.2)
        }
    }

    private func end() {
        isClosing = true
        isAway = true
        ended = time
        glow.go(to: .gone, over: 3.0)
    }

    // MARK: The film

    private func point(_ x: CGFloat, _ y: CGFloat) {
        from = pointer
        goal = CGPoint(x: x, y: y)
        moved = time
    }

    func pass(_ seconds: Double) {
        time += seconds
        glow.advance(by: seconds)
        // The words go quickly and come slowly.
        wait = max(0, wait - seconds)
        if isAway || wait == 0 { away = min(max(away + (isAway ? seconds / 0.7 : -seconds / 1.0), 0), 1) }
        if !isAway || wait == 0 { near = min(max(near + (small != nil && isAway ? seconds / 0.8 : -seconds / 0.5), 0), 1) }
        if near == 0, !isAway { small = nil }
        if time >= Glow.start, isAway || wait == 0 { show.stage.advance(by: seconds) }
        if wait == 0 || !isAway { small?.advance(by: seconds) }
    }

    /// The film: over the question of macOS to the third page, and then out.
    func play(only moments: [Double]? = nil, _ each: (CGImage) throws -> Void) async throws {
        var wanted = moments ?? []
        let button = CGPoint(x: place.left + 160, y: place.top + 446), show = show
        var beats: [(at: Double, what: () throws -> Void)] = []
        var now = Glow.start + Loom.Opening.end + 0.6
        func at(_ wait: Double, _ what: @escaping () throws -> Void) {
            now += wait
            beats.append((now, what))
        }
        func click(after wait: Double, _ what: @escaping () -> Void) {
            at(wait) { self.point(button.x, button.y) }
            at(1.0) { self.pressedAt = self.time; what() }
        }
        click(after: 0) { show.flow.goOn() }
        click(after: 3.0) { show.flow.add() }
        at(2.8) { self.point(Self.question.x + 110, Self.question.y + 48) }
        at(1.5) { self.pressedAt = self.time }
        at(0.35) { self.allowed = self.time; show.host.source = .added }
        at(3.8) { self.point(self.place.left + 160, self.place.top + 490) }
        at(1.0) { self.pressedAt = self.time; show.flow.close() }
        at(3.4) {}
        print("the film takes \(now) seconds")
        if moments == nil {
            // One telling picture first, for players that show it before they play.
            let last = try Desk(painter, look, glow.manner, moves: false)
            for _ in 0..<3 { last.pass(2) }
            try each(last.draw())
        }
        while time < now, moments == nil || !wanted.isEmpty {
            while let beat = beats.first, beat.at <= time {
                beats.removeFirst()
                try beat.what()
            }
            await settle()
            pass(1.0 / 60)
            if moments != nil {
                guard let next = wanted.first, time >= next else { continue }
                wanted.removeFirst()
            }
            try autoreleasepool { try each(try draw()) }
        }
    }

    /// The window of choices comes by the main queue.
    private func settle() async { await withCheckedContinuation { done in DispatchQueue.main.async { done.resume() } } }

    // MARK: One page

    func turn(to page: WelcomePage) async throws {
        while show.flow.page != page { show.flow.goOn() }
        for _ in 0..<3 { pass(2) }
        guard page == .type else { return }
        for letter in TypeSheet.keys { try show.press(String(letter), 0) }
        try show.press(" ", 49)
        try show.press("\r", 36)
        for letter in "arigatou" { try show.press(String(letter), 0) }
        await settle()
        pass(1)
    }

    func turnToCorner() {
        while show.flow.page != .add { show.flow.goOn() }
        show.flow.add()
        for _ in 0..<80 { pass(0.1) }
    }

    // MARK: The picture

    func draw() throws -> CGImage {
        let size = MadeUpDesk.size, scale = MadeUpDesk.scale
        let c = try canvas(desk.back.width, desk.back.height)
        let all = CGRect(origin: .zero, size: size)
        c.scaleBy(x: scale, y: scale)
        c.draw(desk.back, in: all)
        if small != nil { drawQuestion(c, alpha: Ease.both((time - pressed - 0.6) / 0.4) * (allowed.map { 1 - Ease.both((time - $0) / 0.4) } ?? 1)) }
        func put(_ image: CGImage, _ x: CGFloat, _ y: CGFloat, _ wide: CGFloat, _ high: CGFloat, _ alpha: Double) {
            guard alpha > 0.002 else { return }
            c.saveGState()
            c.setAlpha(alpha)
            c.draw(image, in: CGRect(x: x, y: size.height - y - high, width: wide, height: high))
            c.restoreGState()
        }
        if glow.manner == .wrapping {
            c.draw(desk.dock, in: all)
            put(desk.soft, 0, 0, size.width, size.height, glow.softness)
        }
        let threads = show.stage.loom?.picture()
        c.interpolationQuality = .none
        c.draw(try light.draw(Drawing(frame: glow.frame(with: threads?.frame))), in: all)
        c.interpolationQuality = .default
        // The light is behind the Dock.
        if glow.manner == .melting { c.draw(desk.dock, in: all) }
        c.draw(desk.bar, in: all)
        let clear = 1 - Ease.both(away), below = CGFloat(Ease.both(away)) * 16
        if let threads, time >= Glow.start, clear > 0.002 || isClosing {
            // At the end all of it goes down with the light.
            let sink = isClosing ? CGFloat(Ease.both((time - ended) / 2.6)) * 420 : 0
            let alpha = isClosing ? 1 - Ease.both((time - ended - 0.35) / 1.35) : clear
            put(try figure.draw(threads), place.left - CGFloat(Self.margin.x), place.top - CGFloat(Self.margin.y) + sink, 940, 560 + MadeUpDesk.dock, alpha)
            put(try picture(of: show.stage), place.left, place.top + (isClosing ? sink : below), WelcomeStage.size.width, WelcomeStage.size.height, clear)
            let list = show.choices.window
            if !list.isHidden { put(try picture(of: list), place.left + list.frame.minX, place.top + list.frame.minY, list.frame.width, list.frame.height, clear) }
        }
        if let small, let loom = small.loom {
            let clear = Ease.both(near), x = place.corner.x, y = place.corner.y + CGFloat(1 - clear) * 12
            put(try smallFigure.draw(loom.picture()), x, y, 340, 256, clear)
            put(try picture(of: small), x, y, 340, 256, clear)
        }
        drawPointer(c)
        guard let image = c.makeImage() else { throw Movie.Failure(what: "no picture") }
        return image
    }

    /// How well each text can be read where the ground under it is worst. A place is as large as a stroke of
    /// the letters.
    func contrasts() throws -> [(String, Double)] {
        let image = try light.draw(Drawing(frame: glow.frame(with: show.stage.loom?.picture().frame)))
        guard let data = image.dataProvider?.data as Data? else { return [] }
        let row = image.bytesPerRow
        var texts: [(String, CGRect, NSColor)] = []
        func look(_ view: NSView, _ root: NSView, _ origin: CGPoint) {
            if view.isHidden || view.alphaValue < 0.5 { return }
            let rect = view.convert(view.bounds, to: root).offsetBy(dx: origin.x, dy: origin.y)
            if let label = view as? NSTextField, let color = label.attributedStringValue.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor,
               color.alphaComponent > 0.5 { texts.append((label.stringValue, rect, color)) }
            if let button = view as? WelcomeButton, button.keyEquivalent.isEmpty { texts.append((button.title, rect.insetBy(dx: 8, dy: 6), self.look.second)) }
            view.subviews.forEach { look($0, root, origin) }
        }
        if let small { look(small, small, place.corner) } else { look(show.stage, show.stage, CGPoint(x: place.left, y: place.top)) }
        func luminance(_ c: SIMD3<Double>) -> Double {
            func part(_ x: Double) -> Double { x <= 0.04045 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4) }
            return 0.2126 * part(c.x) + 0.7152 * part(c.y) + 0.0722 * part(c.z)
        }
        return texts.map { text, rect, color in
            let ink = SIMD3(Double(color.redComponent), Double(color.greenComponent), Double(color.blueComponent)), alpha = Double(color.alphaComponent)
            var worst = 100.0
            for y in stride(from: Int(rect.minY), to: Int(rect.maxY) - 2, by: 2) {
                for x in stride(from: Int(rect.minX), to: Int(rect.maxX) - 2, by: 2) {
                    var sum = SIMD4<Double>.zero
                    for k in 0..<9 {
                        let i = (y + k / 3) * row + (x + k % 3) * 4
                        sum += SIMD4(Double(data[i + 2]), Double(data[i + 1]), Double(data[i]), Double(data[i + 3])) / (255 * 9)
                    }
                    for back in [0.0, 1.0] {
                        let ground = SIMD3(sum.x, sum.y, sum.z) + (1 - sum.w) * back, seen = ground + (ink - ground) * alpha
                        let (a, b) = (luminance(ground), luminance(seen))
                        worst = min(worst, (max(a, b) + 0.05) / (min(a, b) + 0.05))
                    }
                }
            }
            return (text.replacingOccurrences(of: "\n", with: ""), worst)
        }
    }

    /// The question that macOS asks, as a plain picture of it.
    private func drawQuestion(_ c: CGContext, alpha: Double) {
        let size = MadeUpDesk.size, middle = Self.question
        guard alpha > 0 else { return }
        NSGraphicsContext.saveGraphicsState()
        c.saveGState()
        c.setAlpha(alpha)
        c.beginTransparencyLayer(auxiliaryInfo: nil)
        NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: false)
        let isDark = look.isDark
        func box(_ rect: NSRect, _ radius: CGFloat, _ color: NSColor) {
            color.setFill()
            NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
        }
        func text(_ string: String, _ size: CGFloat, _ weight: NSFont.Weight, _ color: NSColor, _ x: CGFloat, _ y: CGFloat) {
            let text = NSAttributedString(string: string, attributes: [.font: NSFont.systemFont(ofSize: size, weight: weight), .foregroundColor: color])
            text.draw(at: NSPoint(x: x - text.size().width / 2, y: MadeUpDesk.size.height - y - text.size().height / 2))
        }
        let ink = isDark ? NSColor(white: 0.95, alpha: 1) : NSColor(white: 0.12, alpha: 1)
        c.setShadow(offset: CGSize(width: 0, height: -40), blur: 100, color: CGColor(gray: 0, alpha: 0.4))
        box(NSRect(x: middle.x - 330, y: size.height - middle.y - 250, width: 660, height: 480), 14, isDark ? NSColor(white: 0.17, alpha: 1) : NSColor(white: 0.965, alpha: 1))
        box(NSRect(x: middle.x - 205, y: size.height - middle.y - 84, width: 410, height: 168), 20, isDark ? NSColor(white: 0.24, alpha: 1) : .white)
        c.setShadow(offset: .zero, blur: 0, color: nil)
        text("システム設定", 13, .semibold, ink, middle.x, middle.y - 208)
        text("“Sururi”が“するり”を有効にすることを許可しますか？", 13, .semibold, ink, middle.x, middle.y - 22)
        let grey = isDark ? NSColor(white: 0.38, alpha: 1) : NSColor(white: 0.90, alpha: 1)
        box(NSRect(x: middle.x - 187, y: size.height - middle.y - 64, width: 180, height: 32), 16, grey)
        box(NSRect(x: middle.x + 7, y: size.height - middle.y - 64, width: 180, height: 32), 16, time - pressedAt < 0.3 ? grey.blended(withFraction: 0.3, of: ink) ?? grey : grey)
        text("許可しない", 13, .medium, ink, middle.x - 97, middle.y + 48)
        text("許可", 13, .medium, ink, middle.x + 97, middle.y + 48)
        c.endTransparencyLayer()
        c.restoreGState()
        NSGraphicsContext.restoreGraphicsState()
    }

    private func drawPointer(_ c: CGContext) {
        let share = Ease.both((time - moved) / 0.9)
        pointer = CGPoint(x: from.x + (goal.x - from.x) * share, y: from.y + (goal.y - from.y) * share)
        guard pointer.x < MadeUpDesk.size.width else { return }
        let down = time - pressedAt < 0.16 ? 0.9 : 1.0
        c.saveGState()
        c.translateBy(x: pointer.x, y: MadeUpDesk.size.height - pointer.y)
        c.scaleBy(x: 1.15 * down, y: -1.15 * down)
        let arrow = CGMutablePath()
        arrow.addLines(between: [(0, 0), (0, 16.4), (3.8, 12.9), (6.3, 18.8), (8.9, 17.7), (6.4, 11.9), (11.6, 11.6)].map { CGPoint(x: $0.0, y: $0.1) })
        arrow.closeSubpath()
        c.setShadow(offset: CGSize(width: 0, height: -2), blur: 5, color: CGColor(gray: 0, alpha: 0.4))
        c.addPath(arrow)
        c.setFillColor(CGColor(gray: 0.05, alpha: 1))
        c.fillPath()
        c.setShadow(offset: .zero, blur: 0, color: nil)
        c.addPath(arrow)
        c.setStrokeColor(CGColor(gray: 1, alpha: 1))
        c.setLineWidth(1.3)
        c.setLineJoin(.round)
        c.strokePath()
        c.restoreGState()
    }
}

/// Writes an H.264 film of 60 pictures a second.
@MainActor
private final class Film {
    private let writer: AVAssetWriter, input: AVAssetWriterInput, adaptor: AVAssetWriterInputPixelBufferAdaptor
    private let width: Int, height: Int
    private var count: Int64 = 0

    init(_ file: URL, _ width: Int, _ height: Int, rate: Int) throws {
        try? FileManager.default.removeItem(at: file)
        (self.width, self.height) = (width, height)
        writer = try AVAssetWriter(outputURL: file, fileType: .mp4)
        input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: width, AVVideoHeightKey: height,
            AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: rate, AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel],
        ])
        adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA, kCVPixelBufferWidthKey as String: width,
            kCVPixelBufferHeightKey as String: height,
        ])
        writer.add(input)
        writer.startWriting()
        writer.startSession(atSourceTime: .zero)
    }

    func add(_ image: CGImage) throws {
        while !input.isReadyForMoreMediaData { usleep(500) }
        var buffer: CVPixelBuffer?
        guard let pool = adaptor.pixelBufferPool, CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer) == kCVReturnSuccess, let buffer
        else { throw Movie.Failure(what: "no buffer") }
        CVPixelBufferLockBaseAddress(buffer, [])
        let context = CGContext(
            data: CVPixelBufferGetBaseAddress(buffer), width: width, height: height, bitsPerComponent: 8,
            bytesPerRow: CVPixelBufferGetBytesPerRow(buffer), space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        context?.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        CVPixelBufferUnlockBaseAddress(buffer, [])
        adaptor.append(buffer, withPresentationTime: CMTime(value: count, timescale: 60))
        count += 1
    }

    func finish() async {
        input.markAsFinished()
        await writer.finishWriting()
    }
}

/// `film`, `desk` with moments of the film, or `pages`, each with the appearance and the manner.
@MainActor
func welcome(_ words: [String], into folder: URL) async throws {
    guard words.count > 2, let manner = WelcomeManner(rawValue: words[2]), let painter = Painter() else { throw Movie.Failure(what: "no painter") }
    let look = words[1] == "dark" ? WelcomeLook.dark : .light, name = "\(words[2])-\(words[1])"
    func save(_ image: CGImage, _ name: String) throws { try Movie.png(image).write(to: folder.appending(path: name + ".png")) }
    switch words[0] {
    case "pages":
        for page in WelcomePage.allCases {
            let desk = try Desk(painter, look, manner, moves: false)
            try await desk.turn(to: page)
            try save(desk.draw(), "\(name)-\(page)")
        }
        let desk = try Desk(painter, look, manner, moves: false)
        desk.turnToCorner()
        try save(desk.draw(), "\(name)-small")
    case "contrast":
        // Over white and over black, which is the worst that any desktop can be.
        for page in WelcomePage.allCases.map({ $0 as WelcomePage? }) + [nil] {
            let desk = try Desk(painter, look, manner, moves: true)
            if let page { try await desk.turn(to: page) } else { desk.turnToCorner() }
            var worst: [String: Double] = [:]
            for _ in 0..<4 {
                for (words, value) in try desk.contrasts() { worst[words] = min(worst[words] ?? 100, value) }
                desk.pass(4)
            }
            let text = worst.sorted { $0.value < $1.value }.prefix(4).map { "\($0.key) \(String(format: "%.1f", $0.value))" }
            print(name, page.map { "\($0)" } ?? "small", text.joined(separator: " | "))
        }
    case "desk":
        var names = words.dropFirst(3).map { $0 }
        try await Desk(painter, look, manner).play(only: names.compactMap(Double.init)) { try save($0, "\(name)-at-\(names.removeFirst())") }
    case "film":
        let film = try Film(folder.appending(path: "raw-\(name).mp4"), 2880, 1800, rate: 90_000_000)
        try await Desk(painter, look, manner).play { try film.add($0) }
        await film.finish()
    default: throw Movie.Failure(what: "unknown \(words[0])")
    }
}
