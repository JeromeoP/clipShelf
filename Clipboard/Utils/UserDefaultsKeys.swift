import Foundation

/// Centralized UserDefaults keys to avoid magic strings throughout the codebase
extension UserDefaults {
    enum Keys {
        static let appShortcut = "AppShortcut"
        static let launchAtLogin = "LaunchAtLogin"
        static let maxImageSize = "MaxImageSize"
        static let disableHapticFeedback = "DisableHapticFeedback"
        static let closeAppOnCopy = "CloseAppOnCopy"
        static let hasCompletedOnboarding = "HasCompletedOnboarding"
        static let neverShowShortcutTip = "NeverShowShortcutTip"
        static let clipboardHistory = "ClipboardHistory"
        static let pinnedClipboardItems = "PinnedClipboardItems"
        static let pinShortcut = "PinShortcut"
        static let unpinShortcut = "UnpinShortcut"
        static let editShortcut = "EditShortcut"
        static let hasRequestedReviewAfterOnboarding = "HasRequestedReviewAfterOnboarding"
    }
    
    // MARK: - Convenience Accessors
    
    var appShortcut: String {
        get { string(forKey: Keys.appShortcut) ?? "⌘ ⇧ V" }
        set { set(newValue, forKey: Keys.appShortcut) }
    }

    var launchAtLoginEnabled: Bool {
        get { bool(forKey: Keys.launchAtLogin) }
        set { set(newValue, forKey: Keys.launchAtLogin) }
    }
    
    var maxImageSize: Int {
        get {
            let value = integer(forKey: Keys.maxImageSize)
            return value > 0 ? value : 4000 // Default to 4000px for high quality with SQLite
        }
        set { set(newValue, forKey: Keys.maxImageSize) }
    }
    
    var disableHapticFeedback: Bool {
        get { bool(forKey: Keys.disableHapticFeedback) }
        set { set(newValue, forKey: Keys.disableHapticFeedback) }
    }
    
    var closeAppOnCopy: Bool {
        get { bool(forKey: Keys.closeAppOnCopy) }
        set { set(newValue, forKey: Keys.closeAppOnCopy) }
    }
    
    var hasCompletedOnboarding: Bool {
        get { bool(forKey: Keys.hasCompletedOnboarding) }
        set { set(newValue, forKey: Keys.hasCompletedOnboarding) }
    }
    
    var neverShowShortcutTip: Bool {
        get { bool(forKey: Keys.neverShowShortcutTip) }
        set { set(newValue, forKey: Keys.neverShowShortcutTip) }
    }
    
    var pinShortcut: String {
        get { string(forKey: Keys.pinShortcut) ?? "P" }
        set { set(newValue, forKey: Keys.pinShortcut) }
    }
    
    var unpinShortcut: String {
        get { string(forKey: Keys.unpinShortcut) ?? "U" }
        set { set(newValue, forKey: Keys.unpinShortcut) }
    }
    
    var editShortcut: String {
        get { string(forKey: Keys.editShortcut) ?? "E" }
        set { set(newValue, forKey: Keys.editShortcut) }
    }

    var hasRequestedReviewAfterOnboarding: Bool {
        get { bool(forKey: Keys.hasRequestedReviewAfterOnboarding) }
        set { set(newValue, forKey: Keys.hasRequestedReviewAfterOnboarding) }
    }
}

