import AppKit

/// The sheet that asks which period to delete.
final class DeletePeriodSheet: NSViewController {
    static let titles = ["この 1 時間", "今日", "この 7 日間", "この 30 日間", "日付を選ぶ"]
    private static let width: CGFloat = 340

    var onDelete: (DeletePeriod) -> Void = { _ in }

    private let now: Date
    private let calendar: Calendar
    let choice = PopUp()
    let from = NSDatePicker()
    let through = NSDatePicker()
    let confirm = Button("消す")
    let cancel = Button("キャンセル")

    init(now: Date, calendar: Calendar) {
        self.now = now
        self.calendar = calendar
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    /// What is chosen.
    var period: DeletePeriod {
        switch choice.indexOfSelectedItem {
        case 1: .today
        case 2: .lastWeek
        case 3: .lastMonth
        case 4: .days(from: from.dateValue, through: through.dateValue)
        default: .lastHour
        }
    }

    override func viewDidAppear() {
        super.viewDidAppear()
        // An update must be able to end the process.
        view.window?.preventsApplicationTerminationWhenModal = false
    }

    override func loadView() {
        choice.show(Self.titles, selected: 0)
        choice.onChoose = { [weak self] _ in self?.update() }
        for picker in [from, through] {
            picker.datePickerStyle = .textFieldAndStepper
            picker.datePickerElements = .yearMonthDay
            picker.calendar = calendar
            picker.timeZone = calendar.timeZone
            picker.locale = Locale(identifier: "ja_JP")
            picker.target = self
            picker.action = #selector(update)
        }
        from.dateValue = calendar.date(byAdding: .day, value: -7, to: now) ?? now
        through.dateValue = now

        confirm.hasDestructiveAction = true
        confirm.onClick = { [weak self] in
            guard let self else { return }
            let period = period
            close()
            onDelete(period)
        }
        cancel.keyEquivalent = "\u{1b}"
        cancel.onClick = { [weak self] in self?.close() }

        let box = FormBox([
            FormBox.row("消す期間", choice), FormBox.row("から", from), FormBox.row("まで", through),
        ])
        let buttons = NSStackView(views: [cancel, confirm])
        buttons.spacing = 10
        let warning = NSTextField(labelWithString: "元には戻せません。")
        warning.font = .systemFont(ofSize: 12)
        warning.textColor = Palette.dynamic { $0.secondOnBack }
        view = NSView()
        for part in [box, warning, buttons] as [NSView] {
            part.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(part)
        }
        NSLayoutConstraint.activate([
            view.widthAnchor.constraint(equalToConstant: Self.width),
            box.topAnchor.constraint(equalTo: view.topAnchor, constant: 20),
            box.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 20),
            box.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -20),
            warning.topAnchor.constraint(equalTo: box.bottomAnchor, constant: 10),
            warning.leadingAnchor.constraint(equalTo: box.leadingAnchor, constant: FormBox.inset),
            buttons.topAnchor.constraint(equalTo: warning.bottomAnchor, constant: 16),
            buttons.trailingAnchor.constraint(equalTo: box.trailingAnchor),
            buttons.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -20),
        ])
        update()
    }

    /// The dates count only if they are chosen, and then they must be in order.
    @objc func update() {
        let byDate = choice.indexOfSelectedItem == Self.titles.count - 1
        from.isEnabled = byDate
        through.isEnabled = byDate
        confirm.isEnabled = period.seconds(now: now, calendar: calendar) != nil
    }

    private func close() {
        presentingViewController?.dismiss(self)
    }
}
