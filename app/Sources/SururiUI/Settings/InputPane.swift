import AppKit

/// How typing behaves.
final class InputPane: SettingsPane {
    private let preferences: Preferences
    let english = Switch()
    let suggests = Switch()
    let digits = PopUp()
    let symbols = PopUp()
    let space = PopUp()

    init(_ preferences: Preferences) {
        self.preferences = preferences
        super.init()
    }

    override func build() -> [NSView] {
        english.onChange = { [preferences] in preferences.findsEnglish = $0 }
        suggests.onChange = { [preferences] in preferences.suggests = $0 }
        digits.onChoose = { [preferences] in preferences.fullWidthDigits = $0 == 1 }
        symbols.onChoose = { [preferences] in preferences.fullWidthSymbols = $0 == 0 }
        space.onChoose = { [preferences] in preferences.fullWidthSpace = $0 == 0 }
        return [
            FormBox([
                FormBox.row("英単語を自動で見分ける", english),
                FormBox.row("打っている途中に候補を出す", suggests),
                FormBox.row("数字", digits),
                FormBox.row("記号", symbols),
                FormBox.row("スペース", space),
            ]),
            note("見分けないときは、大文字を打つと、そこから確定するまでが英字になります。"),
        ]
    }

    override func refresh() {
        english.show(preferences.findsEnglish)
        suggests.show(preferences.suggests)
        digits.show(["半角", "全角"], selected: preferences.fullWidthDigits ? 1 : 0)
        symbols.show(["全角", "半角"], selected: preferences.fullWidthSymbols ? 0 : 1)
        space.show(["全角", "半角"], selected: preferences.fullWidthSpace ? 0 : 1)
    }
}
