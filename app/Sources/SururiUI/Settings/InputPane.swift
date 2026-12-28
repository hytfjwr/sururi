import AppKit

/// How typing behaves.
final class InputPane: SettingsPane {
    private let preferences: Preferences
    let digits = PopUp()
    let symbols = PopUp()
    let space = PopUp()
    let suggests = Switch()

    init(_ preferences: Preferences) {
        self.preferences = preferences
        super.init()
    }

    override func build() -> [NSView] {
        digits.onChoose = { [preferences] in preferences.fullWidthDigits = $0 == 1 }
        symbols.onChoose = { [preferences] in preferences.fullWidthSymbols = $0 == 0 }
        space.onChoose = { [preferences] in preferences.fullWidthSpace = $0 == 0 }
        suggests.onChange = { [preferences] in preferences.suggests = $0 }
        return [
            FormBox([
                FormBox.row("数字", digits),
                FormBox.row("記号", symbols),
                FormBox.row("スペース", space),
                FormBox.row("打っている途中に候補を出す", suggests),
            ])
        ]
    }

    override func refresh() {
        digits.show(["半角", "全角"], selected: preferences.fullWidthDigits ? 1 : 0)
        symbols.show(["全角", "半角"], selected: preferences.fullWidthSymbols ? 0 : 1)
        space.show(["全角", "半角"], selected: preferences.fullWidthSpace ? 0 : 1)
        suggests.show(preferences.suggests)
    }
}
