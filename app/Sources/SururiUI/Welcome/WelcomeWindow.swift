import AppKit

/// Greets the person when Sururi is opened for the first time: how it is added, how it types, and where its
/// settings are. It wraps the screen in light instead of being a window on it.
@MainActor
public final class WelcomeWindow {
    public var onClose: (() -> Void)?

    private let host: any WelcomeHost
    private let method: InputMethod
    private let version: String
    private let surroundings: WelcomeSurroundings
    /// All that is there only while the welcome is.
    private(set) var showing: WelcomeShowing?

    public convenience init(host: any WelcomeHost, method: InputMethod, version: String) {
        self.init(host: host, method: method, version: version, .real)
    }

    init(host: any WelcomeHost, method: InputMethod, version: String, _ surroundings: WelcomeSurroundings) {
        (self.host, self.method, self.version, self.surroundings) = (host, method, version, surroundings)
    }

    public var isVisible: Bool { showing != nil }

    /// Shows it, or brings it back if something else is in front.
    public func show() {
        if let showing, !showing.isClosing { return showing.comeForward() }
        // One that is on its way out does not come back. The next takes its place, and nobody is told of an end.
        let old = showing
        showing = nil
        old?.finish()
        let showing = WelcomeShowing(host, method, version, surroundings)
        self.showing = showing
        showing.onEnd = { [weak self, weak showing] in
            guard let self, self.showing === showing else { return }
            self.showing = nil
            onClose?()
        }
        // The shader takes a moment to compile, and the app may be answering keys.
        Task { [weak showing, surroundings] in
            let painter = await surroundings.makePainter()
            showing?.begin(painter)
        }
    }

    public func close() { showing?.close() }
}

/// What the welcome finds on this Mac. Tests give another one, which puts nothing on the screen.
@MainActor
struct WelcomeSurroundings {
    struct Screen: Equatable {
        var id: CGDirectDisplayID = 0
        /// In the coordinates of all screens, from the lower left.
        var frame: NSRect
        /// Without the menu bar and the Dock.
        var visible: NSRect
        /// The height of the menu bar, or 0 where it is hidden, as in the space of an app in full screen.
        var bar: CGFloat = 0
        var scale: CGFloat

        /// How much larger than drawn all of it is shown. The pages are made for a screen of 1680 by 1050 points,
        /// and would be lost on a much larger one. The steps keep the lines sharp.
        var zoom: CGFloat { max(1, (min(frame.width / 1680, frame.height / 1050) * 4).rounded(.down) / 4) }

        /// In the points of the pages, not in those of the screen.
        var place: WelcomePlace {
            WelcomePlace(screen: CGSize(width: frame.width / zoom, height: frame.height / zoom), lift: max(24, (visible.minY - frame.minY) / zoom), bar: bar / zoom)
        }
    }

    /// The one with this number, or if there is none, the one that has the keyboard.
    var screen: (CGDirectDisplayID?) -> Screen?
    var makePainter: () async -> Painter?
    var isDark: () -> Bool
    /// Whether anything may move.
    var moves: () -> Bool
    /// Whether the person has the screen read to them, and would only wait for the opening.
    var isSpoken: () -> Bool
    /// Puts a window in front of the others.
    var present: (NSWindow) -> Void
    /// Whether anybody sees it.
    var isSeen: (NSWindow) -> Bool
    /// The app in front, and where it is told that another one is.
    var front: () -> pid_t?
    var apps: NotificationCenter
    /// Where it is told what happens to the windows of Sururi and to the screens.
    var windows: NotificationCenter
    /// The clock of the screen, or nil if the time is told by somebody else.
    var makeClock: (Screen, Any, Selector) -> CADisplayLink?

    static let real = WelcomeSurroundings(
        screen: { id in
            (find(id) ?? NSScreen.main ?? NSScreen.screens.first).map {
                Screen(id: number($0) ?? 0, frame: $0.frame, visible: $0.visibleFrame, bar: bar($0), scale: $0.backingScaleFactor)
            }
        },
        makePainter: { await Task.detached(priority: .userInitiated) { Painter() }.value },
        isDark: { NSApp.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua },
        moves: { !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion },
        isSpoken: { NSWorkspace.shared.isVoiceOverEnabled },
        present: { $0.orderFrontRegardless() },
        isSeen: { $0.occlusionState.contains(.visible) },
        front: { NSWorkspace.shared.frontmostApplication?.processIdentifier },
        apps: NSWorkspace.shared.notificationCenter,
        windows: .default,
        makeClock: { find($0.id)?.displayLink(target: $1, selector: $2) })

    /// The app in front may have asked for the menu bar to be hidden. If this is wrong, a strip under the bar is
    /// all that is missing or too much.
    private static func bar(_ screen: NSScreen) -> CGFloat {
        let isHidden = !NSApp.currentSystemPresentationOptions.isDisjoint(with: [.fullScreen, .autoHideMenuBar, .hideMenuBar])
        return isHidden ? 0 : screen.frame.maxY - screen.visibleFrame.maxY
    }

    private static func number(_ screen: NSScreen) -> CGDirectDisplayID? {
        screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
    }
    private static func find(_ id: CGDirectDisplayID?) -> NSScreen? { id.flatMap { id in NSScreen.screens.first { number($0) == id } } }
}
