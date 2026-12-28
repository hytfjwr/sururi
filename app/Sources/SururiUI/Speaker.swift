import AppKit

/// Says through VoiceOver what the windows show that never get its cursor. Whoever uses it asks first
/// whether it is on, so that nobody else pays for the texts.
@MainActor
struct Speaker {
    var isOn: () -> Bool
    var say: (String) -> Void

    static let voiceOver = Speaker(
        isOn: { NSWorkspace.shared.isVoiceOverEnabled },
        say: { text in
            // What was selected before is no longer worth hearing to its end.
            NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested, userInfo: [
                .announcement: text, .priority: NSAccessibilityPriorityLevel.high.rawValue,
            ])
        })

    /// Such as 会議室、もしかして、17 件中 2 件目.
    static func text(_ parts: String?..., row: Int, of count: Int, isAll: Bool = true) -> String {
        (parts.compactMap { $0 } + ["\(count) 件\(isAll ? "中" : "以上のうち") \(row + 1) 件目"]).joined(separator: "、")
    }
}
