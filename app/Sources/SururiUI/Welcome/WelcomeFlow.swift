/// The pages of the welcome window, in their order.
enum WelcomePage: Int, CaseIterable {
    case title, add, select, type, short, settings

    /// Whether there is anything left to do on it.
    func isNeeded(_ source: InputSourceState) -> Bool {
        switch self {
        case .add: source == .absent
        case .select: source != .selected
        default: true
        }
    }

    var figure: Figure {
        switch self {
        case .title: .mark
        case .add: .check
        case .select: .globe
        case .type: .paper
        case .short: .short
        case .settings: .menu
        }
    }
}

/// Which page is shown, and what makes it turn. It knows nothing of how that looks.
@MainActor
final class WelcomeFlow {
    private let host: any WelcomeHost
    private(set) var page = WelcomePage.title
    /// Those that were needed when the window was opened. The marks at the top stand for them.
    let pages: [WelcomePage]
    /// macOS has been asked to add Sururi, or the person is doing it by hand. The window makes room then.
    private(set) var isWaiting = false { didSet { if isWaiting != oldValue { onWait(isWaiting) } } }
    private(set) var isByHand = false
    /// Whether it has been added while the window was open.
    private(set) var hasAdded = false

    var onTurn: (WelcomePage) -> Void = { _ in }
    var onWait: (Bool) -> Void = { _ in }
    var onEnd: () -> Void = {}

    init(_ host: any WelcomeHost) {
        self.host = host
        let source = host.source
        pages = WelcomePage.allCases.filter { $0.isNeeded(source) }
        host.onSourceChange = { [weak self] in self?.sourceChanged() }
    }

    var next: WelcomePage? { WelcomePage.allCases.first { $0.rawValue > page.rawValue && $0.isNeeded(host.source) } }
    var previous: WelcomePage? { WelcomePage.allCases.last { $0.rawValue < page.rawValue && $0.isNeeded(host.source) } }

    func goOn() {
        isWaiting = false
        if let next { turn(to: next) } else { onEnd() }
    }

    func goBack() {
        if isWaiting { return isWaiting = false }
        if let previous { turn(to: previous) }
    }

    func add(byHand: Bool = false) {
        isByHand = byHand
        isWaiting = true
        if byHand { host.openSystemSettings() } else { host.addSource() }
    }

    func select() { host.selectSource() }

    /// The page turns by itself once what it asks for is done.
    private func sourceChanged() {
        if page == .add, host.source != .absent { hasAdded = true }
        if !page.isNeeded(host.source) { goOn() }
    }

    private func turn(to page: WelcomePage) {
        self.page = page
        onTurn(page)
    }

    func close() { onEnd() }

    func end() { host.onSourceChange = nil }
}
