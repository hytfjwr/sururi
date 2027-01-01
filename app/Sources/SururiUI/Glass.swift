import AppKit

/// What the windows with the candidates and with the history are made of.
enum Material {
    /// Lets nothing through.
    case paper
    /// The glass of macOS under a veil of paper, so that every text can be read.
    case glass

    /// What this macOS has and the person wants now. Tests put their own in.
    @MainActor static var ask: () -> Material = {
        let reduces = NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
        return choose(hasGlass: hasGlass, reducesTransparency: reduces, increasesContrast: Palette.ask().increases)
    }

    static var hasGlass: Bool {
        if #available(macOS 26.0, *) { true } else { false }
    }

    static func choose(hasGlass: Bool, reducesTransparency: Bool, increasesContrast: Bool) -> Material {
        hasGlass && !reducesTransparency && !increasesContrast ? .glass : .paper
    }
}

/// How the glass looks by itself, and what lies on it.
enum Glass {
    /// The grey of the glass over black and over white, with a bit to spare. macOS lets the person choose how
    /// clear glass is, and these belong to the clearest. Dark glass over white is lighter in a low window.
    static func ends(isDark: Bool) -> [Double] { isDark ? [0.05, 0.74] : [0.39, 0.97] }

    /// How much of the colour of paper lies on the glass.
    static func veil(isDark: Bool) -> Double { isDark ? 0.68 : 0.56 }

    /// How much more of it lies where something is only shown.
    static let quiet = 0.35
}

/// The content of a window: a view that fills it, on glass or not.
final class WindowGround: NSView {
    private var view: NSView
    private let radius: CGFloat
    private var glass: NSView?
    private(set) var material = Material.paper

    /// `radius` is that of the corners of the glass. On paper the view draws its own.
    init(_ view: NSView, radius: CGFloat) {
        self.view = view
        self.radius = radius
        super.init(frame: view.frame)
        addSubview(view)
        follow()
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    /// Has another view in the place of the one that is in the window.
    func show(_ other: NSView) {
        if other === view { return }
        view.superview?.replaceSubview(view, with: other)
        view = other
    }

    /// Changes to what the person wants now. For a window that is about to open.
    func follow() {
        let now = Material.ask()
        if now == material { return }
        material = now
        view.removeFromSuperview()
        glass?.removeFromSuperview()
        glass = nil
        if #available(macOS 26.0, *), now == .glass {
            let glass = NSGlassEffectView(frame: bounds)
            glass.cornerRadius = radius
            glass.autoresizingMask = [.width, .height]
            let veil = Veil(frame: bounds)
            veil.radius = radius
            veil.addSubview(view)
            glass.contentView = veil
            addSubview(glass)
            self.glass = glass
        } else {
            addSubview(view)
        }
        Self.redraw(view)
    }

    /// Makes the view, which is as large as the window, draw `size` over all of it.
    func fit(_ size: NSSize) {
        // Glass gives its content a new size only when it is laid out.
        glass?.layoutSubtreeIfNeeded()
        TextSize.fit(view, size)
    }

    private static func redraw(_ view: NSView) {
        view.needsDisplay = true
        view.subviews.forEach(redraw)
    }
}

/// The colour of paper on the glass. It is not drawn: to fill a window with a colour that lets something
/// through takes longer than all the texts on it.
private final class Veil: NSView {
    var radius: CGFloat = 0

    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        layer?.backgroundColor = Palette.on(.glass).back.cgColor
        layer?.cornerRadius = radius
    }
}

extension NSView {
    /// The colours for what the window is made of.
    var palette: Palette { .on((window?.contentView as? WindowGround)?.material ?? .paper) }
}
