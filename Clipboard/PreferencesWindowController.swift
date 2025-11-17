//
//  PreferencesWindowController.swift
//  Clipboard
//
//  Created by Jerome Planken on 24/12/2024.
//

import Cocoa

class PreferencesWindowController: NSWindowController {
    override init(window: NSWindow?) {
        let preferencesViewController = PreferencesViewController()
        let preferencesWindow = NSWindow(contentViewController: preferencesViewController)
        
        // Configure window according to HIG
        preferencesWindow.title = "Settings"
        preferencesWindow.setContentSize(NSSize(width: 540, height: 520)) // Increased height for storage settings
        preferencesWindow.styleMask = [.titled, .closable, .miniaturizable]
        preferencesWindow.center()
        
        // Standard opaque look for settings (avoid Liquid Glass here)
        preferencesWindow.backgroundColor = .windowBackgroundColor
        preferencesWindow.isOpaque = true
        
        // Set window behavior
        preferencesWindow.hidesOnDeactivate = false
        preferencesWindow.isMovableByWindowBackground = true
        
        // Set accessibility for preferences window
        preferencesWindow.setAccessibilityRole(.window)
        preferencesWindow.setAccessibilityLabel("Settings")
        preferencesWindow.setAccessibilityHelp("Configure application settings and keyboard shortcuts")
        
        super.init(window: preferencesWindow)
        
        // Ensure window appears in front when opened
        window?.level = .floating
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    override func windowDidLoad() {
        super.windowDidLoad()
        
        // Center window when loaded
        window?.center()
        
        // Set window to be non-fullscreenable
        window?.collectionBehavior = [.managed, .participatesInCycle]
    }
}
