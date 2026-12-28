import AppKit
import UniformTypeIdentifiers

/// An app as the list shows it.
struct ListedApp {
    var id: String
    var name: String
    var icon: NSImage
}

/// What this Mac says about apps.
@MainActor
struct AppList {
    /// The apps with windows that are running now.
    var running: () -> [ListedApp]
    /// The installed app with a bundle identifier.
    var installed: (String) -> ListedApp?

    /// Names for the apps that are excluded from the start, in case they are not installed.
    private static let names = [
        "com.1password.1password": "1Password", "com.agilebits.onepassword7": "1Password 7",
        "com.apple.keychainaccess": "キーチェーンアクセス", "com.apple.Passwords": "パスワード",
    ]

    private static var generic: NSImage { NSWorkspace.shared.icon(for: .applicationBundle) }

    static let system = AppList(
        running: {
            NSWorkspace.shared.runningApplications.compactMap { app in
                guard app.activationPolicy == .regular, let id = app.bundleIdentifier else { return nil }
                return ListedApp(id: id, name: app.localizedName ?? id, icon: app.icon ?? generic)
            }
        },
        installed: { id in
            guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return nil }
            var name = FileManager.default.displayName(atPath: url.path)
            if name.hasSuffix(".app") { name.removeLast(4) }
            return ListedApp(id: id, name: name, icon: NSWorkspace.shared.icon(forFile: url.path))
        })

    func app(_ id: String) -> ListedApp {
        installed(id) ?? ListedApp(id: id, name: Self.names[id] ?? id, icon: Self.generic)
    }

    /// The running apps that are not in the list yet, each once, by name.
    func addable(to excluded: [String]) -> [ListedApp] {
        var seen = Set(excluded)
        return running().filter { seen.insert($0.id).inserted }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
}
