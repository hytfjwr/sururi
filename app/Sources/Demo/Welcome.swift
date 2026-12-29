// Draws the welcome without showing it: pictures of its pages, and a film of the whole on a made-up desk.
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
        try draw { commands in if let paper { painter.draw(drawing, on: paper, into: target, commands) } }
    }

    func draw(_ lights: [Frame]) throws -> CGImage { try draw { painter.draw(lights: lights, size: size, into: target, $0) } }

    private func draw(_ body: (any MTLCommandBuffer) -> Void) throws -> CGImage {
        guard let commands = painter.queue.makeCommandBuffer() else { throw Movie.Failure(what: "no commands") }
        body(commands)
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
    func addSource() -> Bool { true }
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
    let store = HistoryStore(directory: place.appending(path: "history"), keys: OneKey(), seed: [], now: { 1_800_000_000 })
    store.start()
    // Never started, so there is no file of it.
    let words = WordStore(file: place.appending(path: "words"), sealer: NoSealer())
    return InputMethod(
        try DictionaryFile(build.appending(path: "sururi.dic")), store, words, Preferences(defaults), choices: choices, isSecure: { false }, front: { nil })
}

/// Hides nothing, since nothing is kept.
private struct NoSealer: Sealer {
    func seal(_ plain: Data) -> Data { plain }
    func open(_ sealed: Data) -> Data { sealed }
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

/// The course of the welcome on a made-up screen.
@MainActor
private final class Desk {
    private let painter: Painter
    private let look: WelcomeLook
    private let desk: MadeUpDesk
    private let host = MadeUpHost()
    private let choices = DrawnChoices()
    let course: WelcomeCourse
    /// The text field wants one. It is never shown.
    private let window: NSWindow
    let place = WelcomePlace(screen: MadeUpDesk.size, lift: MadeUpDesk.dock)
    private let light, figure, smallFigure: Still
    private var time: Double { course.time }
    private var pointer = CGPoint(x: 1500, y: 700), goal = CGPoint(x: 1500, y: 700), from = CGPoint(x: 1500, y: 700), moved = -10.0
    private var pressedAt = -10.0, allowed: Double?, asked = 0.0
    private static let question = CGPoint(x: 640, y: 372)

    init(_ painter: Painter, _ look: WelcomeLook, moves: Bool = true) throws {
        (self.painter, self.look) = (painter, look)
        desk = try MadeUpDesk(isDark: look.isDark)
        course = WelcomeCourse(host, try makeMethod(choices), version: "0.3.0", look, place, moves: moves, painter: painter)
        light = try Still(light: painter, MadeUpDesk.size)
        figure = try Still(figure: painter, WelcomeSky.figureSize(place), margin: WelcomeSky.margin, letters: Loom.word)
        smallFigure = try Still(figure: painter, Point(340, 256), margin: .zero)
        window = NSWindow(contentRect: course.stage.frame, styleMask: .borderless, backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: look.isDark ? .darkAqua : .aqua)
        window.backgroundColor = .clear
        window.contentView = course.stage
        choices.window.appearance = window.appearance
    }

    private func press(_ text: String, _ code: UInt16) throws {
        guard let sheet = course.stage.sheet as? TypeSheet, let event = NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, characters: text,
            charactersIgnoringModifiers: text, isARepeat: false, keyCode: code) else { throw Movie.Failure(what: "no field") }
        course.stage.typed(event)
        sheet.field.keyDown(with: event)
        // AppKit draws the line under it on a screen only.
        guard let storage = sheet.field.textStorage else { return }
        storage.removeAttribute(.underlineStyle, range: NSRange(location: 0, length: storage.length))
        let marked = sheet.field.markedRange()
        if marked.location != NSNotFound { storage.addAttribute(.underlineStyle, value: 1, range: marked) }
    }

    func pass(_ seconds: Double) { course.advance(by: seconds) }

    // MARK: The film

    private func point(_ x: CGFloat, _ y: CGFloat) {
        from = pointer
        goal = CGPoint(x: x, y: y)
        moved = time
    }

    /// The whole way: over the question of macOS, through all pages, and out.
    func play(only moments: [Double]? = nil, _ each: (CGImage) throws -> Void) async throws {
        var wanted = moments ?? []
        let button = CGPoint(x: place.left + 118, y: place.top + 438), flow = course.flow
        var beats: [(at: Double, what: () throws -> Void)] = []
        var now = Glow.start + Loom.Opening.end + 0.4
        func at(_ wait: Double, _ what: @escaping () throws -> Void) {
            now += wait
            beats.append((now, what))
        }
        func click(after wait: Double, _ what: @escaping () -> Void) {
            at(wait) { self.point(button.x + 14, button.y + 6) }
            at(1.0) { self.pressedAt = self.time; what() }
        }
        click(after: 0) { flow.goOn() }
        click(after: 2.6) { self.asked = self.time; flow.add() }
        at(2.6) { self.point(Self.question.x + 110, Self.question.y + 48) }
        at(1.3) { self.pressedAt = self.time }
        at(0.35) { self.allowed = self.time; self.host.source = .added }
        click(after: 3.6) { flow.select() }
        at(0.4) { self.point(button.x + 40, button.y + 60) }
        at(2.0) {}
        for letter in TypeSheet.keys { at(0.085) { try self.press(String(letter), 0) } }
        at(0.5) { try self.press(" ", 49) }
        at(0.7) { try self.press("\r", 36) }
        at(0.4) {}
        for letter in "arigatou" { at(0.10) { try self.press(String(letter), 0) } }
        at(0.8) { try self.press("\t", 48) }
        at(0.7) { try self.press("\r", 36) }
        click(after: 0.2) { flow.goOn() }
        click(after: 4.6) { flow.goOn() }
        click(after: 6.6) { flow.goOn() }
        at(3.4) {}
        print("the film takes \(now) seconds")
        if moments == nil {
            // One telling picture first, for players that show it before they play.
            let last = try Desk(painter, look, moves: false)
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
        while course.flow.page != page { course.flow.goOn() }
        for _ in 0..<3 { pass(2) }
        guard page == .type else { return }
        for letter in TypeSheet.keys { try press(String(letter), 0) }
        try press(" ", 49)
        try press("\r", 36)
        for letter in "arigatou" { try press(String(letter), 0) }
        await settle()
        pass(1)
    }

    func turnToCorner(isPaused: Bool = false) {
        while course.flow.page != .add { course.flow.goOn() }
        if isPaused { course.pause() } else { course.flow.add() }
        for _ in 0..<80 { pass(0.1) }
    }

    // MARK: The picture

    func draw() throws -> CGImage {
        let size = MadeUpDesk.size, scale = MadeUpDesk.scale
        let c = try canvas(desk.back.width, desk.back.height)
        let all = CGRect(origin: .zero, size: size)
        c.scaleBy(x: scale, y: scale)
        c.draw(desk.back, in: all)
        if course.flow.isWaiting || allowed != nil {
            drawQuestion(c, alpha: Ease.both((time - asked - 0.6) / 0.4) * (allowed.map { 1 - Ease.both((time - $0) / 0.4) } ?? 1))
        }
        func put(_ image: @autoclosure () throws -> CGImage, _ rect: CGRect, _ standing: WelcomeCourse.Standing) rethrows {
            guard standing.alpha > 0.002 else { return }
            c.saveGState()
            c.setAlpha(standing.alpha)
            c.draw(try image(), in: CGRect(x: rect.minX, y: size.height - rect.maxY - standing.below, width: rect.width, height: rect.height))
            c.restoreGState()
        }
        c.draw(desk.dock, in: all)
        put(desk.soft, all, .init(alpha: course.glow.softness))
        let threads = course.stage.loom?.picture()
        c.interpolationQuality = .none
        c.draw(try light.draw(course.glow.frames(with: threads?.frame)), in: all)
        c.interpolationQuality = .default
        c.draw(desk.bar, in: all)
        if let threads { try put(figure.draw(threads), WelcomeSky.figureRect(place), course.figure) }
        try put(picture(of: course.stage), CGRect(origin: CGPoint(x: place.left, y: place.top), size: WelcomeStage.size), course.page)
        let list = choices.window
        if !list.isHidden { try put(picture(of: list), list.frame.offsetBy(dx: place.left, dy: place.top), course.page) }
        if let small = course.small, let loom = small.loom {
            let rect = CGRect(origin: place.corner, size: WelcomeAside.size)
            try put(smallFigure.draw(loom.picture()), rect, course.corner)
            try put(picture(of: small), rect, course.corner)
        }
        drawPointer(c)
        guard let image = c.makeImage() else { throw Movie.Failure(what: "no picture") }
        return image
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

/// `film`, `desk` with moments of the film, or `pages`, each with the appearance.
@MainActor
func welcome(_ words: [String], into folder: URL) async throws {
    guard words.count > 1, let painter = Painter() else { throw Movie.Failure(what: "no painter") }
    let look = words[1] == "dark" ? WelcomeLook.dark : .light, name = words[1]
    func save(_ image: CGImage, _ name: String) throws { try Movie.png(image).write(to: folder.appending(path: name + ".png")) }
    switch words[0] {
    case "pages":
        for page in WelcomePage.allCases {
            let desk = try Desk(painter, look, moves: false)
            try await desk.turn(to: page)
            try save(desk.draw(), "\(name)-\(page)")
        }
        for isPaused in [false, true] {
            let desk = try Desk(painter, look, moves: false)
            desk.turnToCorner(isPaused: isPaused)
            try save(desk.draw(), "\(name)-\(isPaused ? "later" : "small")")
        }
    case "desk":
        var names = words.dropFirst(2).map { $0 }
        try await Desk(painter, look).play(only: names.compactMap(Double.init)) { try save($0, "\(name)-at-\(names.removeFirst())") }
    case "film":
        let film = try Film(folder.appending(path: "raw-\(name).mp4"), 2880, 1800, rate: 90_000_000)
        try await Desk(painter, look).play { try film.add($0) }
        await film.finish()
    default: throw Movie.Failure(what: "unknown \(words[0])")
    }
}
