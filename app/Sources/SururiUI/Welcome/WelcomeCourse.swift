import CoreGraphics
import SururiCore

/// The course of the welcome from the first light to the last: which page is up, what steps aside, and how
/// far. It knows neither windows nor a clock, so that a film and a test see what the screen shows.
@MainActor
final class WelcomeCourse {
    /// What is to be seen: the page over the whole screen, the small one in the corner, or soon nothing.
    enum Spot { case page, corner, gone }
    /// How much of a part is there, and how far it is under its place.
    struct Standing {
        var alpha = 0.0
        var below = 0.0
    }

    let flow: WelcomeFlow
    let stage: WelcomeStage
    let glow: Glow
    let look: WelcomeLook
    private let moves: Bool
    private let painter: Painter?

    private(set) var spot = Spot.page
    /// What stands in the corner. It stays until it has faded.
    private(set) var small: WelcomeAside?
    private var side = WelcomeAside.Side.later
    /// Where it stands, from the top left of the screen.
    var smallRect: CGRect { glow.place.corner(side) }
    private(set) var time = 0.0
    /// When the page came up, at first or again.
    private var came = 0.0
    /// How far the page has gone, and how far the small one has come.
    private var away = 0.0, near = 0.0
    /// The words wait until the light is where they are to stand.
    private var wait = 0.0
    private var ended = 0.0
    /// The page was up when the end began, so it goes down with the light.
    private var isSinking = false

    /// Called when it takes another way, so that a clock that rests goes on.
    var onChange: () -> Void = {}

    init(
        _ host: any WelcomeHost, _ method: InputMethod, version: String, _ look: WelcomeLook, _ place: WelcomePlace, moves: Bool, painter: Painter?
    ) {
        // Without a graphics processor there are only pictures that stand still.
        let moves = moves && painter != nil
        (self.look, self.moves, self.painter) = (look, moves, painter)
        flow = WelcomeFlow(host)
        stage = WelcomeStage(flow, look, method, version: version, moves: moves, painter: painter)
        glow = Glow(look, place, moves: moves)
        stage.onWish = { [weak self] in self?.grant($0, host) }
        flow.onTurn = { [weak self] _ in self?.turn() }
        flow.onWait = { [weak self] in self?.waits($0) }
        flow.onOther = { [weak self] in
            self?.small?.tell(of: $0)
            self?.change()
        }
        flow.onEnd = { [weak self] in self?.close() }
    }

    // MARK: What happens

    private func grant(_ wish: WelcomeWish, _ host: any WelcomeHost) {
        switch wish {
        case .goOn: flow.goOn()
        case .add: flow.add()
        case .select: flow.select()
        case .openWords: host.openSettings(.words)
        case .openSettings: host.openSettings(.first)
        }
    }

    private func turn() {
        stage.turn()
        // On the way back from the corner it is further, and the words wait for it.
        if spot == .page { glow.go(to: .page(flow.page), over: wait > 0 ? 2.0 : 2.4) }
        change()
    }

    private func waits(_ isWaiting: Bool) {
        if isWaiting { stepAside(.adding) } else { comeBack() }
    }

    /// The person has turned to something else. What is left of the welcome waits in the corner.
    func pause() { if spot == .page { stepAside(.later) } }
    var isPaused: Bool { spot == .corner && !flow.isWaiting }
    /// The page has come up so lately that the person may still be doing what they meant to do before: going back
    /// to the app they came from, or closing the system settings.
    var hasJustCome: Bool { spot == .page && time - came < 3 }

    private func stepAside(_ side: WelcomeAside.Side) {
        guard spot != .gone else { return }
        spot = .corner
        self.side = side
        stage.skipOpening()
        small = WelcomeAside(
            side, flow.words, look, moves: moves, painter: painter,
            onBack: { [weak self] in
                guard let self else { return }
                if flow.isWaiting { flow.goBack() } else { comeBack() }
            },
            onOpen: { [weak self] in self?.flow.openSystemSettings() },
            onClose: { [weak self] in self?.close() })
        near = 0
        wait = moves ? 1.1 : 0
        glow.go(to: .corner(side))
        change()
    }

    private func change() {
        isBusy = true
        onChange()
    }

    func comeBack() {
        guard spot == .corner else { return }
        spot = .page
        came = time
        wait = moves ? 1.0 : 0
        glow.go(to: .page(flow.page), over: 2.2)
        change()
    }

    func close() {
        guard spot != .gone else { return }
        isSinking = spot == .page && away == 0
        spot = .gone
        ended = time
        glow.go(to: .gone, over: 3.0)
        change()
    }

    /// Nothing of it is to be seen any more.
    var isOver: Bool { spot == .gone && time - ended > (moves ? 3.1 : 0.6) }

    /// A click or a key during the opening makes it hurry, and does nothing else.
    func hurry() -> Bool {
        guard spot == .page, let loom = stage.loom, loom.isOpening else { return false }
        loom.skipOpening()
        glow.hurry()
        return true
    }

    // MARK: Time

    /// Returns whether anything moves that would be missed in a slower picture. If not even the light drifts,
    /// `isStill` says so.
    @discardableResult func advance(by seconds: Double) -> Bool {
        time += seconds
        glow.advance(by: seconds, flow: stage.loom?.flow ?? 0)
        wait = max(0, wait - seconds)
        let before = (away, near)
        // The words go quickly and come slowly.
        if spot != .page { away = min(1, away + seconds / (moves ? 0.7 : 0.4)) } else if wait == 0 { away = max(0, away - seconds / (moves ? 1.0 : 0.5)) }
        if small != nil, spot == .corner {
            if wait == 0 { near = min(1, near + seconds / (moves ? 0.8 : 0.5)) }
        } else {
            near = max(0, near - seconds / 0.5)
            if near == 0 { small = nil }
        }
        // The clock must not rest before it has told that some time has passed.
        var isBusy = before != (away, near) || wait > 0 || !glow.hasArrived || spot == .gone || hasJustCome
        if hasBegun, spot != .page || wait == 0, stage.advance(by: seconds) { isBusy = true }
        if let small, wait == 0 || spot != .corner, small.advance(by: seconds) { isBusy = true }
        self.isBusy = isBusy
        return isBusy
    }

    private var isBusy = true
    var isStill: Bool { !isBusy && (stage.loom?.isStill ?? true) }

    private var hasBegun: Bool { !moves || time >= Glow.start }

    // MARK: Where everything is

    /// The words and the buttons.
    var page: Standing {
        guard hasBegun else { return Standing() }
        let gone = Ease.both(away)
        return Standing(alpha: 1 - gone, below: spot == .gone ? sink : moves ? gone * 16 : 0)
    }

    /// The thread. At the end it goes down with the light, and is seen a little longer than the words.
    var figure: Standing {
        guard spot == .gone, moves, isSinking else { return page }
        return Standing(alpha: 1 - Ease.both((time - ended - 0.35) / 1.35), below: sink)
    }

    private var sink: Double { moves ? Ease.both((time - ended) / 2.6) * 420 : 0 }

    var corner: Standing {
        let come = Ease.both(near)
        // It comes from the same edge as its light.
        return Standing(alpha: come, below: moves ? (1 - come) * (glow.place.isHigh(side) ? -12 : 12) : 0)
    }
}
