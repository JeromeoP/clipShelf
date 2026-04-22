import Carbon
import Cocoa

class KeyEventManager {
    let clipboardManager: ClipboardManager
    var clipboardWindowController: ClipboardWindowController?
    var hotKeyRef: EventHotKeyRef?
    var eventHandler: EventHandlerRef?
    private var currentHotKeyID: UInt32 = 0 // Incremental ID to avoid conflicts

    init(clipboardManager: ClipboardManager) {
        self.clipboardManager = clipboardManager
        clipboardWindowController = ClipboardWindowController(clipboardManager: clipboardManager)
        installEventHandler()
        registerCurrentShortcut()
        NotificationCenter.default.addObserver(self, selector: #selector(updateShortcut(_:)), name: .shortcutUpdated, object: nil)
    }
    
    deinit {
        NotificationCenter.default.removeObserver(self, name: .shortcutUpdated, object: nil)
        unregisterHotkey()
        removeEventHandler()
    }

    private func installEventHandler() {
        var eventSpec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let callback: EventHandlerUPP = { (nextHandler, event, userData) -> OSStatus in
            guard let userData = userData else { return OSStatus(eventNotHandledErr) }
            let manager = Unmanaged<KeyEventManager>.fromOpaque(userData).takeUnretainedValue()
            manager.handleHotKeyEvent(event: event)
            return noErr
        }
        
        let selfPtr = UnsafeMutableRawPointer(Unmanaged.passUnretained(self).toOpaque())
        let status = InstallEventHandler(GetApplicationEventTarget(), callback, 1, &eventSpec, selfPtr, &eventHandler)
        
        if status != noErr {
            Logger.log("Failed to install event handler: \(status)", level: .error, category: Logger.ui)
        }
    }
    
    private func removeEventHandler() {
        if let handler = eventHandler {
            RemoveEventHandler(handler)
            eventHandler = nil
        }
    }
    
    private func handleHotKeyEvent(event: EventRef?) {
        // Post notification - AppDelegate will handle calling toggleClipboardWindow()
        // This also allows onboarding and other components to detect the hotkey press
        NotificationCenter.default.post(name: .toggleClipboardHistory, object: nil)
    }
    
    private func registerCurrentShortcut() {
        let shortcut = UserDefaults.standard.appShortcut
        registerGlobalShortcut(shortcut: shortcut)
    }
    
    // Public method to re-register the current shortcut (called from PreferencesViewController)
    func reregisterShortcut() {
        unregisterHotkey()
        registerCurrentShortcut()
    }
    
    private func unregisterHotkey() {
        if let hotKeyRef = hotKeyRef {
            let status = UnregisterEventHotKey(hotKeyRef)
            if status != noErr {
                Logger.log("Failed to unregister hotkey: \(status)", level: .error, category: Logger.ui)
            }
            self.hotKeyRef = nil
        }
    }

    private func registerGlobalShortcut(shortcut: String) {
        guard let parsedShortcut = KeyboardShortcut.parseHotKey(from: shortcut) else {
            Logger.log("Invalid shortcut format: \(shortcut)", level: .error, category: Logger.ui)

            // Fall back to a known working shortcut to keep the app usable.
            if shortcut != KeyboardShortcut.defaultShortcut {
                registerGlobalShortcut(shortcut: KeyboardShortcut.defaultShortcut)
            }
            return
        }

        // Use incremental ID to avoid conflicts
        currentHotKeyID += 1
        let hotKeyID = EventHotKeyID(signature: fourCharCode("ClpS"), id: currentHotKeyID)
        
        let status = RegisterEventHotKey(
            parsedShortcut.keyCode,
            parsedShortcut.modifiers,
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &hotKeyRef
        )

        if status != noErr {
            Logger.log("Failed to register hotkey: \(status)", level: .error, category: Logger.ui)
        }
    }

    @objc private func updateShortcut(_ notification: Notification) {
        if let newShortcut = notification.object as? String {
            unregisterHotkey()
            registerGlobalShortcut(shortcut: newShortcut)
        }
    }

    func toggleClipboardWindow() {
        if let window = clipboardWindowController?.window, window.isVisible {
            window.close()
        } else {
            clipboardWindowController?.showWindow()
        }
    }
    
    // Helper to create FourCharCode from string
    private func fourCharCode(_ string: String) -> OSType {
        var result: UInt32 = 0
        for char in string.utf8.prefix(4) {
            result = (result << 8) + UInt32(char)
        }
        return result
    }
}
