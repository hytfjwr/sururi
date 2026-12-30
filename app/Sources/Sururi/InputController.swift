import AppKit
import Carbon.HIToolbox
import InputMethodKit
import SururiCore
import SururiUI

/// InputMethodKit makes one for each text field.
@objc(SururiInputController)
final class InputController: IMKInputController {
    private var typing: Typing?

    override init!(server: IMKServer!, delegate: Any!, client: Any!) {
        super.init(server: server, delegate: delegate, client: client)
        guard let client = client as? (any IMKTextInput & NSObjectProtocol) else { return }
        nonisolated(unsafe) let field = client
        typing = MainActor.assumeIsolated {
            Sururi.isInUse = true
            return Typing(Sururi.method, InputClient(field))
        }
    }

    /// InputMethodKit makes all its calls on the main thread, but does not declare it.
    private func main<T: Sendable>(_ body: @MainActor (Typing) -> T) -> T? {
        guard let typing else { return nil }
        return MainActor.assumeIsolated { body(typing) }
    }

    override func recognizedEvents(_ sender: Any!) -> Int { Int(NSEvent.EventTypeMask.keyDown.rawValue) }

    override func handle(_ event: NSEvent!, client sender: Any!) -> Bool {
        guard let event else { return false }
        nonisolated(unsafe) let key = event
        return main { $0.handle(key) } ?? false
    }

    override func activateServer(_ sender: Any!) {
        super.activateServer(sender)
        main { $0.activate() }
    }

    override func deactivateServer(_ sender: Any!) {
        main { $0.deactivate() }
        super.deactivateServer(sender)
    }

    override func commitComposition(_ sender: Any!) { main { $0.commit() } }

    override func hidePalettes() {
        super.hidePalettes()
        main { $0.hide() }
    }

    override func inputControllerWillClose() {
        main { $0.hide() }
        super.inputControllerWillClose()
    }

    override func setValue(_ value: Any!, forTag tag: Int, client sender: Any!) {
        if tag == kTextServiceInputModePropertyTag, let id = value as? String {
            main { $0.select(InputMode(id: id)) }
        } else {
            super.setValue(value, forTag: tag, client: sender)
        }
    }

    // MARK: The menu

    override func menu() -> NSMenu! {
        nonisolated(unsafe) var menu: NSMenu?
        main { menu = $0.menu() }
        return menu
    }

    /// The name of the action comes from the app in front. InputMethodKit would call any method with that name.
    override func doCommand(by selector: Selector!, command info: [AnyHashable: Any]!) {
        if InputMethod.Action.has(selector) { super.doCommand(by: selector, command: info) }
    }

    // InputMethodKit sends the actions of the menu here.
    @objc func openHistory(_ sender: Any?) { main { $0.openHistory() } }
    @objc func registerWord(_ sender: Any?) { main { $0.registerWord() } }
    @objc func toggleRecording(_ sender: Any?) { main { _ in Sururi.method.toggleRecording() } }
    @objc func openSettings(_ sender: Any?) { main { _ in Sururi.method.openSettings() } }
    @objc func openWelcome(_ sender: Any?) { main { _ in Sururi.openWelcome() } }
    @objc func openAbout(_ sender: Any?) { main { _ in Sururi.method.openAbout() } }
}
