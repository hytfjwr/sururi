import AppKit
import SururiCore
import Testing
@testable import SururiUI

/// A view and everything in it.
@MainActor
func all(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(all) }

@available(macOS 26.0, *) @MainActor
func glasses(_ window: NSWindow) -> [NSGlassEffectView] {
    window.contentView.map(all)?.compactMap { $0 as? NSGlassEffectView } ?? []
}

@MainActor @Suite struct GlassTests {
    @Test func glassOnlyWhereItIsAndIsWanted() {
        #expect(Material.choose(hasGlass: true, reducesTransparency: false, increasesContrast: false) == .glass)
        #expect(Material.choose(hasGlass: false, reducesTransparency: false, increasesContrast: false) == .paper)
        #expect(Material.choose(hasGlass: true, reducesTransparency: true, increasesContrast: false) == .paper)
        #expect(Material.choose(hasGlass: true, reducesTransparency: false, increasesContrast: true) == .paper)
        let system = Palette.ask
        defer { Palette.ask = system }
        Palette.ask = { (.controlAccentColor, true) }
        #expect(Material.ask() == .paper)
    }

    /// Runs `body` with what the person wants, which it can change.
    private func wanting(_ material: Material, _ body: @MainActor () throws -> Void) rethrows {
        let system = Material.ask
        defer { Material.ask = system }
        Material.ask = { material }
        try body()
    }

    /// A window that shows something and cannot be seen.
    private func open(_ choices: Panel) throws -> (CandidateWindow, NSWindow) {
        let window = CandidateWindow(speaker: Speaker(isOn: { false }, say: { _ in }))
        window.askScale = { 1 }
        let panel = try #require(window.view.window)
        panel.alphaValue = 0
        show(window, choices)
        return (window, panel)
    }

    private func show(_ window: CandidateWindow, _ choices: Panel) {
        window.show(choices, at: TextPlace(NSRect(x: 300, y: 600, width: 1, height: 20)), level: 0)
    }

    private func layers(_ layer: CALayer) -> [CALayer] { [layer] + (layer.sublayers ?? []).flatMap(layers) }

    private let glance = panel(keys("kaigi"))
    private let page = panel(keys("kikaiwo") + [KeyPress(.space), KeyPress(.space)])

    @Test func paperLetsNothingThrough() throws {
        try wanting(.paper) {
            for look in [NSAppearance.Name.aqua, .darkAqua] {
                let (window, panel) = try open(page)
                defer { window.hide() }
                let image = try drawn(window.view, look: look)
                let size = window.view.bounds.size
                #expect(image.alpha(size.width / 2, size.height - 3) == 1 && image.alpha(size.width - 2, size.height / 2) == 1)
                // Round corners, and the shadow of the window follows them.
                #expect(image.alpha(0, 0) == 0 && image.alpha(1, size.height - 1.5) == 0 && image.alpha(4, 4) == 1)
                #expect(panel.hasShadow && !panel.isOpaque && panel.backgroundColor == .clear)
                if #available(macOS 26.0, *) { #expect(glasses(panel).isEmpty) }
            }
        }
    }

    /// Pictures are made of views without a window, and nothing lies under those.
    @Test func aViewByItselfIsWhole() throws {
        try wanting(.glass) {
            let view = CandidateView()
            let (content, _) = try #require(CandidateWindow.content(page))
            view.frame.size = view.show(content)
            let image = try drawn(view)
            #expect(view.window == nil && image.alpha(view.bounds.width / 2, view.bounds.height - 3) == 1)
            let history = try drawn(HistoryView())
            #expect(history.alpha(8, 60) == 1 && history.alpha(8, HistoryView.size.height - 20) == 1)
        }
    }

    /// The veil and the glass are the ground, so the view must not draw one of its own.
    @available(macOS 26.0, *)
    @Test(.enabled(if: Material.hasGlass)) func onePieceOfGlassUnderEverything() throws {
        try wanting(.glass) {
            let (window, panel) = try open(page)
            defer { window.hide() }
            let glass = try #require(glasses(panel).first)
            #expect(glasses(panel).count == 1 && glass.cornerRadius == CandidateView.Metrics.glassRadius)
            #expect(glass.contentView.map(all)?.contains(window.view) == true)
            #expect(panel.hasShadow && !panel.isOpaque && panel.backgroundColor == .clear)
            let size = window.view.bounds.size
            for look in [NSAppearance.Name.aqua, .darkAqua] {
                let image = try drawn(window.view, look: look)
                #expect(image.alpha(size.width / 2, size.height - 3) == 0 && image.alpha(0, 0) == 0)
                #expect(image.alpha(2, 6 + 29 * 1.5) == 1, "the head of the band")
            }
        }
    }

    @available(macOS 26.0, *)
    @Test(.enabled(if: Material.hasGlass)) func theVeilFollowsTheAppearance() throws {
        try wanting(.glass) {
            let (window, panel) = try open(page)
            defer { window.hide() }
            let veil = try #require(glasses(panel).first?.contentView)
            for look in [NSAppearance.Name.aqua, .darkAqua, .aqua] {
                panel.appearance = NSAppearance(named: look)
                CATransaction.flush()
                let color = try #require(veil.layer?.backgroundColor.flatMap(NSColor.init(cgColor:)))
                let isDark = look == .darkAqua
                #expect(abs(color.alphaComponent - Glass.veil(isDark: isDark)) < 0.01)
                #expect((Palette.parts(color).x < 0.5) == isDark && veil.layer?.cornerRadius == CandidateView.Metrics.glassRadius)
            }
        }
    }

    /// Changes of the settings are followed when the window opens the next time, and not before.
    @available(macOS 26.0, *)
    @Test(.enabled(if: Material.hasGlass)) func theNextWindowIsAsThePersonWantsItNow() throws {
        try wanting(.paper) {
            let (window, panel) = try open(page)
            defer { window.hide() }
            @MainActor func ground() throws -> CGFloat {
                try drawn(window.view).alpha(window.view.bounds.width / 2, window.view.bounds.height - 3)
            }
            for (wanted, before, after) in [(Material.glass, 1.0, 0.0), (.paper, 0, 1), (.glass, 1, 0)] {
                Material.ask = { wanted }
                show(window, glance)
                #expect(try ground() == before)
                window.hide()
                show(window, page)
                #expect(try ground() == after && glasses(panel).count == (wanted == .glass ? 1 : 0))
                #expect(window.view.frame.size == panel.frame.size)
            }
        }
    }

    /// Everything has its new size at once.
    @available(macOS 26.0, *)
    @Test(.enabled(if: Material.hasGlass)) func theSizeChangesWithoutAnAnimation() throws {
        try wanting(.glass) {
            let (window, panel) = try open(glance)
            defer { window.hide() }
            #expect(panel.animationBehavior == .none)
            let steps: [(Panel, CGFloat)] = [(page, 1), (glance, 1), (page, 1.5), (glance, 1.5)]
            for (choices, scale) in steps {
                if scale != 1 { window.hide() }
                window.askScale = { scale }
                show(window, choices)
                let size = panel.frame.size
                let glass = try #require(glasses(panel).first)
                #expect(glass.frame.size == size && window.view.frame.size == size)
                #expect(glass.contentView?.frame.size == size)
                panel.displayIfNeeded()
                let root = try #require(panel.contentView?.layer)
                let moving = layers(root).filter { !($0.animationKeys() ?? []).isEmpty }
                #expect(moving.isEmpty)
            }
        }
    }

    @Test(arguments: [Material.paper, .glass]) func aClickReachesTheRow(_ material: Material) throws {
        guard material == .paper || Material.hasGlass else { return }
        try wanting(material) {
            let (window, panel) = try open(page)
            defer { window.hide() }
            for y in [20, panel.frame.height / 2, panel.frame.height - 20] {
                #expect(panel.contentView?.hitTest(NSPoint(x: 60, y: y)) === window.view)
            }
        }
    }

    /// To get the glass ready must not be seen, nor take the keys from the app in front.
    @Test(.enabled(if: Material.hasGlass)) func gettingReadyShowsNothing() throws {
        let system = Material.ask
        defer { Material.ask = system }
        Material.ask = { .glass }
        let window = CandidateWindow(speaker: Speaker(isOn: { false }, say: { _ in }))
        let panel = try #require(window.view.window)
        #expect(!panel.isVisible && !panel.canBecomeKey && !panel.canBecomeMain)
        window.prepare()
        #expect(!panel.isVisible && !panel.isKeyWindow && panel.alphaValue == 1)
        #expect(NSScreen.screens.allSatisfy { !$0.frame.intersects(panel.frame) })
        // The measuring keeps it transparent.
        panel.alphaValue = 0
        window.prepare()
        #expect(!panel.isVisible && panel.alphaValue == 0)
        // One that is open already stays where it is.
        defer { window.hide() }
        show(window, glance)
        let frame = panel.frame
        window.prepare()
        #expect(panel.isVisible && panel.frame == frame)
    }
}
