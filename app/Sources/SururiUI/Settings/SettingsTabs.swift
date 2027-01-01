import AppKit
import SururiCore
import SururiStore

/// The tabs in the toolbar. The window is as high as the chosen one needs.
final class SettingsTabs: NSTabViewController {
    let input: InputPane
    let words: WordsPane
    let history: HistoryPane
    let excluded: ExcludedPane

    private var panes: [SettingsPane] { [input, words, history, excluded] }

    init(_ method: InputMethod, _ environment: SettingsEnvironment) {
        input = InputPane(method.preferences, method.dictionary, environment)
        words = WordsPane(method, environment)
        history = HistoryPane(method.preferences, method.store, environment)
        excluded = ExcludedPane(method.preferences, environment.apps)
        super.init(nibName: nil, bundle: nil)
        tabStyle = .toolbar
        transitionOptions = []
        add(input, "入力", "keyboard")
        add(words, "辞書", "character.book.closed")
        add(history, "履歴", "clock")
        add(excluded, "記録しないアプリ", "shield")
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    private func add(_ pane: SettingsPane, _ title: String, _ symbol: String) {
        pane.title = title
        pane.onResize = { [weak self] in self?.fit() }
        let item = NSTabViewItem(viewController: pane)
        item.label = title
        item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: title)
        addTabViewItem(item)
    }

    override func tabView(_ tabView: NSTabView, didSelect tabViewItem: NSTabViewItem?) {
        super.tabView(tabView, didSelect: tabViewItem)
        fit()
    }

    /// Gives the window the title and the height of the chosen tab. Its top edge stays.
    func fit() {
        guard isViewLoaded, let window = view.window, panes.indices.contains(selectedTabViewItemIndex) else { return }
        let pane = panes[selectedTabViewItemIndex]
        window.title = pane.title ?? ""
        let content = NSRect(x: 0, y: 0, width: SettingsPane.width, height: pane.height)
        var frame = window.frameRect(forContentRect: content)
        frame.origin = NSPoint(x: window.frame.minX, y: window.frame.maxY - frame.height)
        if frame != window.frame { window.setFrame(frame, display: true) }
    }

    func refresh() {
        for pane in panes where pane.isViewLoaded { pane.refresh() }
        fit()
    }

    func select(_ part: SettingsPart) {
        selectedTabViewItemIndex = switch part {
        case .input: 0
        case .words: 1
        case .history: 2
        case .excluded: 3
        }
    }
}

/// The content of one tab: a quiet part at the top that shows something, and the settings below it. Its
/// view is built when the tab is first opened.
class SettingsPane: NSViewController {
    static let width: CGFloat = 540
    /// The names of the settings end at the first, and everything else starts at the second.
    static let nameEnd: CGFloat = 158
    static let axis: CGFloat = 176
    static let margin: CGFloat = 22

    /// Called when the height may have changed.
    var onResize: () -> Void = {}

    private let stack = NSStackView()

    init() {
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    /// The height that the content takes.
    var height: CGFloat {
        loadViewIfNeeded()
        stack.layoutSubtreeIfNeeded()
        return stack.fittingSize.height
    }

    override func loadView() {
        view = NSView(frame: NSRect(x: 0, y: 0, width: Self.width, height: 100))
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 0
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: view.topAnchor),
            stack.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            stack.widthAnchor.constraint(equalToConstant: Self.width),
            view.widthAnchor.constraint(equalToConstant: Self.width),
        ])
        for part in build() {
            stack.addArrangedSubview(part)
            part.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        }
        refresh()
    }

    /// The parts of the pane.
    func build() -> [NSView] { [] }

    /// Shows the values anew. Only after the view has been built.
    func refresh() {}
}
