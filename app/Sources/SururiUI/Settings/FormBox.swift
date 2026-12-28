import AppKit

/// A rounded box with one row for each setting, lines between them.
final class FormBox: NSBox {
    static let inset: CGFloat = 14

    convenience init(_ rows: [NSView]) {
        self.init(frame: .zero)
        boxType = .custom
        titlePosition = .noTitle
        cornerRadius = 10
        borderWidth = 1
        borderColor = .separatorColor
        fillColor = .quaternarySystemFill
        contentViewMargins = .zero

        let stack = NSStackView()
        stack.orientation = .vertical
        stack.spacing = 0
        stack.translatesAutoresizingMaskIntoConstraints = false
        for (i, row) in rows.enumerated() {
            if i > 0 {
                let line = NSBox()
                line.boxType = .separator
                stack.addArrangedSubview(line)
                line.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
            }
            stack.addArrangedSubview(row)
            row.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        }
        guard let content = contentView else { return }
        content.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: content.topAnchor),
            stack.bottomAnchor.constraint(equalTo: content.bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor),
        ])
    }

    /// The label on the left, the controls on the right. The first control is named after the label.
    static func row(_ title: String, _ controls: NSView...) -> NSView {
        let row = NSView()
        let label = NSTextField(labelWithString: title)
        let right = NSStackView(views: controls)
        right.spacing = 10
        controls.first?.setAccessibilityLabel(title)
        for view in [label, right] {
            view.translatesAutoresizingMaskIntoConstraints = false
            row.addSubview(view)
            view.centerYAnchor.constraint(equalTo: row.centerYAnchor).isActive = true
        }
        NSLayoutConstraint.activate([
            row.heightAnchor.constraint(equalToConstant: 40),
            label.leadingAnchor.constraint(equalTo: row.leadingAnchor, constant: inset),
            right.trailingAnchor.constraint(equalTo: row.trailingAnchor, constant: -inset),
            right.leadingAnchor.constraint(greaterThanOrEqualTo: label.trailingAnchor, constant: 12),
        ])
        return row
    }
}

/// A small text under a box, in the secondary colour.
@MainActor
func note(_ text: String) -> NSTextField {
    let label = NSTextField(wrappingLabelWithString: text)
    label.isSelectable = false
    label.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
    label.textColor = .secondaryLabelColor
    label.preferredMaxLayoutWidth = SettingsPane.width - SettingsPane.margin * 2
    return label
}

/// A pop-up button that says which item was chosen.
final class PopUp: NSPopUpButton {
    var onChoose: (Int) -> Void = { _ in }

    /// Replaces the items. The index of the selected one is `selected`.
    func show(_ titles: [String], selected: Int) {
        if itemTitles != titles {
            removeAllItems()
            addItems(withTitles: titles)
        }
        selectItem(at: selected)
        target = self
        action = #selector(chosen)
    }

    @objc private func chosen() { onChoose(indexOfSelectedItem) }
}

final class Switch: NSSwitch {
    var onChange: (Bool) -> Void = { _ in }

    func show(_ on: Bool) {
        state = on ? .on : .off
        target = self
        action = #selector(changed)
    }

    @objc private func changed() { onChange(state == .on) }
}

final class Button: NSButton {
    var onClick: () -> Void = {}

    convenience init(_ title: String, _ onClick: @escaping () -> Void = {}) {
        self.init(frame: .zero)
        self.title = title
        bezelStyle = .push
        self.onClick = onClick
        target = self
        action = #selector(clicked)
    }

    @objc private func clicked() { onClick() }
}
