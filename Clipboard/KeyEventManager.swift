import Carbon
import Cocoa

class KeyEventManager {
    let clipboardManager: ClipboardManager
    var clipboardWindowController: ClipboardWindowController?
    var hotKeyRef: EventHotKeyRef?

    init(clipboardManager: ClipboardManager) {
        Logger.log("Initializing KeyEventManager", category: Logger.ui)
        self.clipboardManager = clipboardManager
        clipboardWindowController = ClipboardWindowController(clipboardManager: clipboardManager)
        registerCurrentShortcut()
        NotificationCenter.default.addObserver(self, selector: #selector(updateShortcut(_:)), name: .shortcutUpdated, object: nil)
    }

    private func registerCurrentShortcut() {
        let shortcut = UserDefaults.standard.appShortcut
        Logger.log("Registering shortcut: \(shortcut)", category: Logger.ui)
        registerGlobalShortcut(shortcut: shortcut)
    }

    private func registerGlobalShortcut(shortcut: String) {
        // Unregister the existing hotkey
        if let hotKeyRef = hotKeyRef {
            Logger.log("Unregistering existing hotkey", category: Logger.ui)
            UnregisterEventHotKey(hotKeyRef)
        }

        // Convert symbols to modifiers and key
        var keyCode: UInt32 = 0
        var modifiers: UInt32 = 0

        // Handle symbol-based shortcuts (⌘ ⇧ V)
        if shortcut.contains("⌘") {
            modifiers |= UInt32(cmdKey)
        }
        if shortcut.contains("⇧") {
            modifiers |= UInt32(shiftKey)
        }
        if shortcut.contains("⌃") {
            modifiers |= UInt32(controlKey)
        }
        if shortcut.contains("⌥") {
            modifiers |= UInt32(optionKey)
        }

        // Extract the key (last character)
        if let lastChar = shortcut.uppercased().last {
            switch lastChar {
            case "V":
                keyCode = UInt32(kVK_ANSI_V)
            case "C":
                keyCode = UInt32(kVK_ANSI_C)
            default:
                Logger.log("Unrecognized key: \(lastChar)", level: .error, category: Logger.ui)
                return
            }
        }

        // Register the new shortcut
        let hotKeyID = EventHotKeyID(signature: OSType(0), id: UInt32(1))
        let status = RegisterEventHotKey(keyCode, modifiers, hotKeyID, GetApplicationEventTarget(), 0, &hotKeyRef)

        if status != noErr {
            Logger.log("Failed to register hotkey: \(status)", level: .error, category: Logger.ui)
        } else {
            Logger.log("Hotkey registered successfully", category: Logger.ui)
        }
    }

    @objc private func showHotkeyChangedAlert() {
        Logger.log("Showing hotkey changed alert", category: Logger.ui)
        let alert = NSAlert()
        alert.messageText = "Hotkey Changed"
        alert.informativeText = "The hotkey has been successfully updated."
        alert.alertStyle = .informational
        alert.addButton(withTitle: "OK")
        alert.runModal()
    }
    
    @objc private func updateShortcut(_ notification: Notification) {
        if let newShortcut = notification.object as? String {
            Logger.log("Updating shortcut to: \(newShortcut)", category: Logger.ui)
            registerGlobalShortcut(shortcut: newShortcut)
            showHotkeyChangedAlert()
        }
    }

    func toggleClipboardWindow() {
        if let window = clipboardWindowController?.window, window.isVisible {
            Logger.log("Closing clipboard window", category: Logger.ui)
            window.close()
        } else {
            Logger.log("Opening clipboard window", category: Logger.ui)
            clipboardWindowController?.showWindow()
        }
    }

    func handleEvent(event: EventRef?) {
        Logger.log("Handling hotkey event", category: Logger.ui)
        toggleClipboardWindow()
    }
}
