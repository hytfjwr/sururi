import AppKit
import QuartzCore

/// One showing of the welcome: its windows, its clock, and what else happens on the Mac meanwhile.
///
/// There are four windows. The first makes all of the desktop soft and takes the clicks beside the page. The
/// second has the light and the thread, and nothing in it can be clicked. The page and the small one in the
/// corner have the controls, and are only there while they can be used.
@MainActor
final class WelcomeShowing: NSObject {
    private let host: any WelcomeHost
    private let method: InputMethod
    private let version: String
    private let surroundings: WelcomeSurroundings
    var onEnd: () -> Void = {}

    private(set) var course: WelcomeCourse?
    private(set) var soft: WelcomePanel?
    private(set) var light: WelcomePanel?
    private(set) var page: WelcomePanel?
    private(set) var small: WelcomePanel?
    private var sky: WelcomeSky?
    private var screen: WelcomeSurroundings.Screen?

    private var link: CADisplayLink?
    private var last: CFTimeInterval = 0
    private var isOver = false
    /// It is on its way out, or has gone.
    var isClosing: Bool { isOver || course?.spot == .gone }

    /// The app in front, as far as it is known.
    private var front: pid_t?
    /// Until then another app that comes to the front does so because a window of Sururi has closed.
    private var expectsApp = Date.distantPast
    /// The window of Sururi that the welcome has made room for.
    private weak var other: NSWindow?

    init(_ host: any WelcomeHost, _ method: InputMethod, _ version: String, _ surroundings: WelcomeSurroundings) {
        (self.host, self.method, self.version, self.surroundings) = (host, method, version, surroundings)
    }

    func begin(_ painter: Painter?) {
        guard course == nil, !isClosing else { return }
        guard let screen = surroundings.screen(nil) else { return finish() }
        self.screen = screen
        let look = surroundings.isDark() ? WelcomeLook.dark : .light
        let course = WelcomeCourse(host, method, version: version, look, screen.place, moves: surroundings.moves(), painter: painter)
        self.course = course
        course.onChange = { [weak self] in self?.wake() }
        if surroundings.isSpoken() { _ = course.hurry() }

        let blur = NSVisualEffectView(frame: NSRect(origin: .zero, size: screen.frame.size))
        // The one that puts the least grey over what is behind it.
        blur.material = .hudWindow
        blur.blendingMode = .behindWindow
        blur.state = .active
        blur.setAccessibilityElement(false)
        let soft = WelcomePanel(blur, look, takesKeys: false)
        soft.alphaValue = 0
        soft.onTouch = { [weak self] in
            self?.touched()
            return true
        }
        let sky = WelcomeSky(look, screen, painter: painter)
        // The menu bar is cut off, and the light does not know.
        let cut = NSView(frame: sky.frame)
        cut.addSubview(sky)
        cut.setAccessibilityElement(false)
        let light = WelcomePanel(cut, look, takesKeys: false)
        light.ignoresMouseEvents = true
        let page = WelcomePanel(Enlarged(course.stage), look, takesKeys: true)
        page.alphaValue = 0
        page.onEscape = { [weak self] in self?.close() }
        page.onTouch = { [weak self] in self?.hurries() ?? false }
        page.onKey = { [weak self] in
            self?.course?.stage.typed($0)
            self?.wake()
        }
        page.onGoBack = { [weak self] in self?.course?.flow.goBack() }
        page.onGoOn = { [weak self] in self?.course?.flow.goOn() }
        (self.soft, self.light, self.page, self.sky) = (soft, light, page, sky)
        lay(screen)
        front = surroundings.front()
        watch()
        // The light is drawn before it is shown, or the screen would flash.
        course.advance(by: 0)
        sky.show(course)
        for window in [soft, light, page] { surroundings.present(window) }
        // Somebody has opened the app itself, so the keys are for it.
        if NSApp.isActive { page.makeKey() }
        startClock(screen)
    }

    private func startClock(_ screen: WelcomeSurroundings.Screen) {
        link?.invalidate()
        last = 0
        link = surroundings.makeClock(screen, self, #selector(tick))
        link?.add(to: .main, forMode: .common)
    }

    /// The person asks for it again.
    func comeForward() {
        guard let course else { return }
        if course.isPaused {
            // The person may be at another screen now.
            move(to: surroundings.screen(nil))
            course.comeBack()
            arrange(course)
        }
        if course.spot == .page { page?.makeKey() }
        wake()
    }

    // MARK: Where the windows are

    private func lay(_ screen: WelcomeSurroundings.Screen) {
        let place = screen.place, frame = screen.frame, zoom = screen.zoom
        // The menu bar stays as it is.
        let free = NSRect(x: frame.minX, y: frame.minY, width: frame.width, height: frame.height - screen.bar)
        soft?.setFrame(free, display: false)
        light?.setFrame(free, display: false)
        func rect(_ x: CGFloat, _ y: CGFloat, _ size: NSSize) -> NSRect {
            NSRect(x: frame.minX + x * zoom, y: frame.maxY - (y + size.height) * zoom, width: size.width * zoom, height: size.height * zoom)
        }
        page?.setFrame(rect(place.left, place.top, WelcomeStage.size), display: false)
        small?.setFrame(rect(place.corner.x, place.corner.y, WelcomeAside.size), display: false)
    }

    @objc private func screensChanged() { move(to: surroundings.screen(screen?.id)) }

    private func move(to new: WelcomeSurroundings.Screen?) {
        guard let old = screen, let new, new != old, let course else { return }
        screen = new
        if new.id != old.id { startClock(new) }
        course.glow.place = new.place
        sky?.lay(new)
        lay(new)
        wake()
    }

    // MARK: The clock

    @objc private func wake() {
        course?.stage.loom?.wake()
        guard link?.isPaused == true else { return }
        last = 0
        link?.isPaused = false
    }

    @objc private func tick(_ link: CADisplayLink) {
        // After a pause it goes on where it was.
        let seconds = last == 0 ? 0 : min(link.targetTimestamp - last, 0.05)
        last = link.targetTimestamp
        advance(by: seconds)
    }

    func advance(by seconds: Double) {
        guard let course, let sky, let light else { return }
        let isBusy = course.advance(by: seconds)
        if course.isOver { return finish() }
        arrange(course)
        let isSeen = surroundings.isSeen(light)
        if isSeen { sky.show(course) }
        // The slow drift needs only half of the pictures.
        link?.preferredFrameRateRange = isBusy ? .init(minimum: 60, maximum: 120, preferred: 60) : .init(minimum: 24, maximum: 60, preferred: 30)
        if course.isStill || (!isSeen && !isBusy) { link?.isPaused = true }
    }

    /// Brings the windows to where the course is.
    private func arrange(_ course: WelcomeCourse) {
        guard let soft, let page, let sky, let screen else { return }
        soft.alphaValue = course.glow.softness
        // Clicks go to what is behind as soon as it is on its way out.
        soft.ignoresMouseEvents = course.spot != .page
        if course.spot == .page {
            if !isUp {
                isUp = true
                sky.hold(nil)
                for window in [soft, page] where !window.isVisible { surroundings.present(window) }
                // Somebody has clicked in the corner to get here, so the keys stay with it.
                if small?.isKeyWindow == true { page.makeKey() }
            }
            let standing = course.page
            page.alphaValue = standing.alpha
            page.setFrameOrigin(NSPoint(
                x: screen.frame.minX + screen.place.left * screen.zoom,
                y: screen.frame.maxY - (screen.place.top + WelcomeStage.size.height + standing.below) * screen.zoom))
        } else if isUp {
            // The window with the keys goes at once, and a picture of it fades.
            isUp = false
            sky.hold(Self.picture(of: course.stage, scale: screen.scale * screen.zoom))
            page.orderOut(nil)
        }
        if course.spot != .page, course.glow.softness < 0.002 { soft.orderOut(nil) }

        if let view = course.small, course.spot == .corner {
            if (small?.contentView as? Enlarged)?.page !== view {
                small?.close()
                let panel = WelcomePanel(Enlarged(view), course.look, takesKeys: true)
                panel.onEscape = { [weak self] in self?.close() }
                panel.alphaValue = 0
                small = panel
                sky.hold(nil, isSmall: true)
                lay(screen)
                surroundings.present(panel)
            }
            small?.alphaValue = course.corner.alpha
        } else if let panel = small {
            panel.contentView.map { sky.hold(Self.picture(of: $0, scale: screen.scale * screen.zoom), isSmall: true) }
            panel.close()
            small = nil
        }
    }

    /// Whether the page has its window.
    private var isUp = true

    private static func picture(of view: NSView, scale: CGFloat) -> CGImage? {
        guard let image = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int(view.bounds.width * scale), pixelsHigh: Int(view.bounds.height * scale), bitsPerSample: 8,
            samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
        image.size = view.bounds.size
        view.cacheDisplay(in: view.bounds, to: image)
        return image.cgImage
    }

    // MARK: What the person does

    private func hurries() -> Bool {
        wake()
        guard course?.hurry() == true else { return false }
        page?.makeKey()
        return true
    }

    /// A click beside the page. From then on the keys are for the page, so that Esc closes it.
    private func touched() {
        if !hurries(), course?.spot == .page { page?.makeKey() }
    }

    // MARK: What else happens on the Mac

    private func watch() {
        let here = NotificationCenter.default, apps = surroundings.apps
        here.addObserver(self, selector: #selector(screensChanged), name: NSApplication.didChangeScreenParametersNotification, object: nil)
        here.addObserver(self, selector: #selector(wake), name: NSWindow.didChangeOcclusionStateNotification, object: light)
        here.addObserver(self, selector: #selector(wake), name: NSWindow.didBecomeKeyNotification, object: page)
        here.addObserver(self, selector: #selector(windowCame), name: NSWindow.didBecomeKeyNotification, object: nil)
        here.addObserver(self, selector: #selector(windowWent), name: NSWindow.willCloseNotification, object: nil)
        apps.addObserver(self, selector: #selector(appActivated), name: NSWorkspace.didActivateApplicationNotification, object: nil)
        apps.addObserver(self, selector: #selector(spaceChanged), name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
    }

    @objc private func appActivated(_ note: Notification) {
        guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
        appCame(app.processIdentifier)
    }

    /// It must not stand before another app that the person goes to. It waits in the corner instead.
    func appCame(_ app: pid_t) {
        let isNew = app != front
        front = app
        guard isNew, app != getpid(), Date() > expectsApp else { return }
        pause()
    }

    @objc private func spaceChanged() {
        pause()
        // The menu bar may be hidden here.
        screensChanged()
    }

    /// The settings, the history or another window of Sururi has come to the front.
    @objc private func windowCame(_ note: Notification) {
        guard let window = note.object as? NSWindow, !(window is WelcomePanel), course?.spot == .page else { return }
        other = window
        pause()
    }

    @objc private func windowWent(_ note: Notification) {
        guard let window = note.object as? NSWindow, window === other else { return }
        other = nil
        expectsApp = Date() + 1
        if course?.isPaused == true { course?.comeBack() }
        wake()
    }

    private func pause() {
        course?.pause()
        wake()
    }

    // MARK: The end

    func close() {
        guard let course else { return finish() }
        course.close()
        wake()
    }

    func finish() {
        guard !isOver else { return }
        isOver = true
        course?.flow.end()
        link?.invalidate()
        link = nil
        NotificationCenter.default.removeObserver(self)
        surroundings.apps.removeObserver(self)
        for window in [soft, light, page, small] {
            window?.close()
            window?.contentView = nil
        }
        (soft, light, page, small, sky, course) = (nil, nil, nil, nil, nil, nil)
        onEnd()
    }
}
