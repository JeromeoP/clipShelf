import Cocoa
import ServiceManagement
import StoreKit

class PreferencesViewController: NSViewController {
    private let shortcutComboBox = NSComboBox()
    private let recordShortcutButton = NSButton()
    private let saveButton = NSButton()
    private let cancelButton = NSButton()
    private var shortcutKeyMonitor: Any?
    private var isRecordingShortcut = false
    
    // Native macOS Toggles
    private let launchAtLoginToggle = NSSwitch()
    private let closeOnCopyToggle = NSSwitch()
    private let disableHapticFeedbackToggle = NSSwitch()
    
    // Action shortcut combo boxes (replaces objc_setAssociatedObject)
    private var pinComboBox: NSComboBox?
    private var unpinComboBox: NSComboBox?
    private var editComboBox: NSComboBox?
    
    private let scrollView = NSScrollView()
    private let stackView = NSStackView()
    private let maxImageSizeSlider = NSSlider()
    private let maxImageSizeLabel = NSTextField(labelWithString: "")
    private static var launchAtLoginStatusCache: Bool?
    private static var didAttemptLaunchAtLoginStatusSync = false
    
    override func loadView() {
        Logger.log("Loading preferences view", category: Logger.ui)
        self.view = NSView()
        self.view.frame = NSRect(x: 0, y: 0, width: 520, height: 600)
        setupUI()
    }

    private func setupUI() {
        Logger.log("Setting up preferences UI", category: Logger.ui)
        
        // Clear all existing subviews and arranged subviews
        view.subviews.forEach { $0.removeFromSuperview() }
        stackView.arrangedSubviews.forEach { stackView.removeArrangedSubview($0); $0.removeFromSuperview() }
        
        // Main container
        let containerView = NSView()
        containerView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(containerView)
        
        // Scroll view for content
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.borderType = .noBorder
        scrollView.drawsBackground = false
        containerView.addSubview(scrollView)
        
        // Document view for scroll view
        let documentView = NSView()
        documentView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.documentView = documentView
        
        // Main stack view for vertical layout
        stackView.orientation = .vertical
        stackView.alignment = .leading
        stackView.spacing = AppDesign.Spacing.xl
        stackView.edgeInsets = NSEdgeInsets(top: AppDesign.Spacing.xl, left: AppDesign.Spacing.xl, bottom: AppDesign.Spacing.xl, right: AppDesign.Spacing.xl)
        stackView.translatesAutoresizingMaskIntoConstraints = false
        documentView.addSubview(stackView)

        // Set accessibility
        view.setAccessibilityRole(.group)
        view.setAccessibilityLabel("Preferences")
        view.setAccessibilityHelp("Configure application settings")

        // Fixed button container at bottom
        let buttonContainer = NSView()
        buttonContainer.translatesAutoresizingMaskIntoConstraints = false
        containerView.addSubview(buttonContainer)
        
        // Separator line above button
        let separator = NSBox()
        separator.boxType = .separator
        separator.translatesAutoresizingMaskIntoConstraints = false
        buttonContainer.addSubview(separator)

        // Cancel button
        cancelButton.title = "Cancel"
        cancelButton.bezelStyle = .rounded
        cancelButton.keyEquivalent = "\u{1b}" // Escape key
        cancelButton.target = self
        cancelButton.action = #selector(cancelSettings)
        cancelButton.translatesAutoresizingMaskIntoConstraints = false
        buttonContainer.addSubview(cancelButton)

        cancelButton.setAccessibilityRole(.button)
        cancelButton.setAccessibilityLabel("Cancel")
        cancelButton.setAccessibilityHelp("Close without saving changes")

        // Save button
        saveButton.title = "Save"
        saveButton.bezelStyle = .rounded
        saveButton.keyEquivalent = "\r"
        saveButton.target = self
        saveButton.action = #selector(saveShortcut)
        saveButton.contentTintColor = .controlAccentColor
        saveButton.translatesAutoresizingMaskIntoConstraints = false
        buttonContainer.addSubview(saveButton)

        saveButton.setAccessibilityRole(.button)
        saveButton.setAccessibilityLabel("Save preferences")
        saveButton.setAccessibilityHelp("Save all preference changes")

        // Constraints
        NSLayoutConstraint.activate([
            // Container fills view
            containerView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            containerView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            containerView.topAnchor.constraint(equalTo: view.topAnchor),
            containerView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            
            // Scroll view fills top portion
            scrollView.leadingAnchor.constraint(equalTo: containerView.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: containerView.trailingAnchor),
            scrollView.topAnchor.constraint(equalTo: containerView.topAnchor),
            scrollView.bottomAnchor.constraint(equalTo: buttonContainer.topAnchor),
            
            // Stack view in document view
            stackView.leadingAnchor.constraint(equalTo: documentView.leadingAnchor),
            stackView.trailingAnchor.constraint(equalTo: documentView.trailingAnchor),
            stackView.topAnchor.constraint(equalTo: documentView.topAnchor),
            stackView.bottomAnchor.constraint(equalTo: documentView.bottomAnchor),
            stackView.widthAnchor.constraint(equalTo: scrollView.widthAnchor),
            
            // Button container at bottom
            buttonContainer.leadingAnchor.constraint(equalTo: containerView.leadingAnchor),
            buttonContainer.trailingAnchor.constraint(equalTo: containerView.trailingAnchor),
            buttonContainer.bottomAnchor.constraint(equalTo: containerView.bottomAnchor),
            buttonContainer.heightAnchor.constraint(equalToConstant: 52),
            
            // Separator
            separator.leadingAnchor.constraint(equalTo: buttonContainer.leadingAnchor),
            separator.trailingAnchor.constraint(equalTo: buttonContainer.trailingAnchor),
            separator.topAnchor.constraint(equalTo: buttonContainer.topAnchor),
            
            // Save button (right side)
            saveButton.trailingAnchor.constraint(equalTo: buttonContainer.trailingAnchor, constant: -AppDesign.Spacing.xl),
            saveButton.centerYAnchor.constraint(equalTo: buttonContainer.centerYAnchor),
            saveButton.widthAnchor.constraint(greaterThanOrEqualToConstant: 80),
            
            // Cancel button (left of Save button)
            cancelButton.trailingAnchor.constraint(equalTo: saveButton.leadingAnchor, constant: -AppDesign.Spacing.md),
            cancelButton.centerYAnchor.constraint(equalTo: buttonContainer.centerYAnchor),
            cancelButton.widthAnchor.constraint(greaterThanOrEqualToConstant: 80),
        ])
        
        // ===== CONTENT SECTIONS =====
        
        // 1. License Section
        addSectionTitle("License")
        let statusRow = createTrialStatusRow()
        stackView.addArrangedSubview(statusRow)
        
        #if DEBUG
        // Debug controls (only in debug builds)
        addSectionTitle("Debug Controls")
        let debugRow = createDebugControlsRow()
        stackView.addArrangedSubview(debugRow)
        addSeparator()
        #endif

        // 2. Keyboard Shortcuts Section
        addSectionTitle("Keyboard Shortcuts")
        
        // Open App shortcut (always read current value from UserDefaults)
        let currentShortcut = UserDefaults.standard.appShortcut
        Logger.log("Loading preferences with shortcut: \(currentShortcut)", category: Logger.ui)
        
        let openAppRow = createAppShortcutRow(
            label: "Open App",
            comboBox: shortcutComboBox,
            defaultValue: currentShortcut
        )
        stackView.addArrangedSubview(openAppRow)
        
        // Action shortcuts in a grid
        let actionsGrid = createActionsShortcutsGrid()
        stackView.addArrangedSubview(actionsGrid)
        
        addSeparator()
        
        // 3. General Section
        addSectionTitle("General")
        
        // Launch at Login Toggle
        launchAtLoginToggle.target = self
        launchAtLoginToggle.action = #selector(toggleLaunchAtLogin)
        launchAtLoginToggle.state = getLaunchAtLoginState() ? .on : .off
        
        let launchAtLoginRow = createToggleRow(
            label: "Launch at login",
            toggle: launchAtLoginToggle,
            helpText: "Automatically start when you log in"
        )
        stackView.addArrangedSubview(launchAtLoginRow)
        
        // Close on Copy Toggle
        closeOnCopyToggle.target = self
        closeOnCopyToggle.action = #selector(toggleCloseOnCopy)
        closeOnCopyToggle.state = UserDefaults.standard.closeAppOnCopy ? .on : .off
        
        let closeOnCopyRow = createToggleRow(
            label: "Close on copy",
            toggle: closeOnCopyToggle,
            helpText: "Close window after copying an item"
        )
        stackView.addArrangedSubview(closeOnCopyRow)
        
        // Disable Haptic Feedback Toggle
        disableHapticFeedbackToggle.target = self
        disableHapticFeedbackToggle.action = #selector(toggleHapticFeedback)
        disableHapticFeedbackToggle.state = UserDefaults.standard.disableHapticFeedback ? .on : .off
        
        let hapticRow = createToggleRow(
            label: "Disable haptic feedback",
            toggle: disableHapticFeedbackToggle,
            helpText: "Turn off trackpad vibrations"
        )
        stackView.addArrangedSubview(hapticRow)
        
        addSeparator()
        
        // 4. Image Quality Section
        addSectionTitle("Image Quality")
        
        let imageSizeContainer = NSStackView()
        imageSizeContainer.orientation = .horizontal
        imageSizeContainer.spacing = AppDesign.Spacing.md
        imageSizeContainer.alignment = .centerY
        
        let imageLabel = NSTextField(labelWithString: "Max image size:")
        imageLabel.font = .systemFont(ofSize: AppDesign.Font.body)
        imageLabel.textColor = .labelColor
        imageSizeContainer.addArrangedSubview(imageLabel)
        
        let currentSize = UserDefaults.standard.maxImageSize
        maxImageSizeSlider.minValue = 100
        maxImageSizeSlider.maxValue = 2000
        maxImageSizeSlider.doubleValue = Double(currentSize)
        maxImageSizeSlider.target = self
        maxImageSizeSlider.action = #selector(imageSizeChanged)
        maxImageSizeSlider.widthAnchor.constraint(equalToConstant: 200).isActive = true
        imageSizeContainer.addArrangedSubview(maxImageSizeSlider)
        
        maxImageSizeLabel.stringValue = "\(currentSize) px"
        maxImageSizeLabel.font = .monospacedSystemFont(ofSize: AppDesign.Font.footnote, weight: .regular)
        maxImageSizeLabel.textColor = .secondaryLabelColor
        maxImageSizeLabel.widthAnchor.constraint(equalToConstant: 60).isActive = true
        imageSizeContainer.addArrangedSubview(maxImageSizeLabel)
        
        stackView.addArrangedSubview(imageSizeContainer)

    }
    
    // MARK: - Helper Methods
    
    private func addSectionTitle(_ title: String) {
        let label = NSTextField(labelWithString: title)
        label.font = .systemFont(ofSize: AppDesign.Font.body, weight: .semibold)
        label.textColor = .labelColor
        stackView.addArrangedSubview(label)
    }
    
    private func addSeparator() {
        let separator = NSBox()
        separator.boxType = .separator
        separator.translatesAutoresizingMaskIntoConstraints = false
        stackView.addArrangedSubview(separator)
        separator.widthAnchor.constraint(equalTo: stackView.widthAnchor, constant: -AppDesign.Spacing.section).isActive = true
    }
    
    private func createActionsShortcutsGrid() -> NSView {
        let container = NSStackView()
        container.orientation = .horizontal
        container.spacing = AppDesign.Spacing.md
        container.distribution = .fillEqually

        // Pin shortcut
        let pinComboBox = NSComboBox()
        pinComboBox.completes = false
        pinComboBox.isEditable = false
        pinComboBox.addItems(withObjectValues: ["P", "⌘ P", "⌘ ⇧ P"])
        pinComboBox.stringValue = UserDefaults.standard.pinShortcut
        
        let pinRow = createCompactShortcutRow(
            label: "Pin",
            comboBox: pinComboBox
        )
        container.addArrangedSubview(pinRow)
        self.pinComboBox = pinComboBox
        
        // Unpin shortcut
        let unpinComboBox = NSComboBox()
        unpinComboBox.completes = false
        unpinComboBox.isEditable = false
        unpinComboBox.addItems(withObjectValues: ["U", "P", "⌘ P", "⌘ ⇧ P"])
        unpinComboBox.stringValue = UserDefaults.standard.unpinShortcut
        
        let unpinRow = createCompactShortcutRow(
            label: "Unpin",
            comboBox: unpinComboBox
        )
        container.addArrangedSubview(unpinRow)
        self.unpinComboBox = unpinComboBox
        
        // Edit shortcut
        let editComboBox = NSComboBox()
        editComboBox.completes = false
        editComboBox.isEditable = false
        editComboBox.addItems(withObjectValues: ["E", "⌘ E", "⌘ ⇧ E"])
        editComboBox.stringValue = UserDefaults.standard.editShortcut
        
        let editRow = createCompactShortcutRow(
            label: "Edit",
            comboBox: editComboBox
        )
        container.addArrangedSubview(editRow)
        self.editComboBox = editComboBox
        
        return container
    }
    
    private func createCompactShortcutRow(label: String, comboBox: NSComboBox) -> NSView {
        let container = NSStackView()
        container.orientation = .vertical
        container.spacing = AppDesign.Spacing.xs
        container.alignment = .leading

        let labelField = NSTextField(labelWithString: label)
        labelField.font = .systemFont(ofSize: AppDesign.Font.caption)
        labelField.textColor = .secondaryLabelColor
        container.addArrangedSubview(labelField)
        
        comboBox.font = .systemFont(ofSize: AppDesign.Font.footnote)
        container.addArrangedSubview(comboBox)

        return container
    }

    private func createAppShortcutRow(label: String, comboBox: NSComboBox, defaultValue: String) -> NSView {
        let container = NSStackView()
        container.orientation = .horizontal
        container.spacing = AppDesign.Spacing.md
        container.alignment = .centerY

        let labelField = NSTextField(labelWithString: label)
        labelField.font = .systemFont(ofSize: AppDesign.Font.body)
        labelField.textColor = .labelColor
        labelField.widthAnchor.constraint(equalToConstant: 100).isActive = true
        container.addArrangedSubview(labelField)
        
        comboBox.completes = false
        comboBox.isEditable = true
        // Clear existing items before adding new ones (important when setupUI is called multiple times)
        comboBox.removeAllItems()
        comboBox.addItems(withObjectValues: KeyboardShortcut.presetShortcuts)
        
        // Set the selected value (use selectItem to ensure it's properly selected)
        if let index = KeyboardShortcut.presetShortcuts.firstIndex(of: defaultValue) {
            comboBox.selectItem(at: index)
        }
        comboBox.stringValue = defaultValue
        
        comboBox.font = .systemFont(ofSize: AppDesign.Font.body)
        comboBox.widthAnchor.constraint(equalToConstant: 120).isActive = true
        container.addArrangedSubview(comboBox)

        recordShortcutButton.title = isRecordingShortcut ? "Press keys..." : "Record Shortcut"
        recordShortcutButton.bezelStyle = .rounded
        recordShortcutButton.target = self
        recordShortcutButton.action = #selector(toggleShortcutRecording)
        container.addArrangedSubview(recordShortcutButton)
        
        Logger.log("ComboBox set to: \(comboBox.stringValue)", category: Logger.ui)
        
        return container
    }
    
    private func createToggleRow(label: String, toggle: NSSwitch, helpText: String) -> NSView {
        let container = NSStackView()
        container.orientation = .vertical
        container.spacing = AppDesign.Spacing.xxs
        container.alignment = .leading

        let topRow = NSStackView()
        topRow.orientation = .horizontal
        topRow.spacing = AppDesign.Spacing.md
        topRow.alignment = .centerY
        
        let labelField = NSTextField(labelWithString: label)
        labelField.font = .systemFont(ofSize: AppDesign.Font.body)
        labelField.textColor = .labelColor
        topRow.addArrangedSubview(labelField)
        
        topRow.addArrangedSubview(toggle)
        
        container.addArrangedSubview(topRow)
        
        let helpLabel = NSTextField(labelWithString: helpText)
        helpLabel.font = .systemFont(ofSize: AppDesign.Font.caption)
        helpLabel.textColor = .tertiaryLabelColor
        container.addArrangedSubview(helpLabel)

        return container
    }

    private func createTrialStatusRow() -> NSView {
        let container = NSStackView()
        container.orientation = .vertical
        container.spacing = AppDesign.Spacing.md
        container.alignment = .leading

        let status = TrialManager.shared.getTrialStatus()
        
        switch status {
        case .active(let daysRemaining):
            let statusLabel = NSTextField(labelWithString: "Trial: \(daysRemaining) days remaining")
            statusLabel.font = .systemFont(ofSize: AppDesign.Font.body)
            statusLabel.textColor = .labelColor
            container.addArrangedSubview(statusLabel)
            
            let purchaseButton = NSButton()
            purchaseButton.title = "Purchase Now (€6)"
            purchaseButton.bezelStyle = .rounded
            purchaseButton.target = self
            purchaseButton.action = #selector(showPurchaseWindow)
            container.addArrangedSubview(purchaseButton)
            
        case .gracePeriod(let daysRemaining):
            let warningLabel = NSTextField(labelWithString: "⚠️ Grace period: \(daysRemaining) days left")
            warningLabel.font = .systemFont(ofSize: AppDesign.Font.body)
            warningLabel.textColor = .systemOrange
            container.addArrangedSubview(warningLabel)
            
            let purchaseButton = NSButton()
            purchaseButton.title = "Purchase Now (€6)"
            purchaseButton.bezelStyle = .rounded
            purchaseButton.target = self
            purchaseButton.action = #selector(showPurchaseWindow)
            purchaseButton.contentTintColor = .systemOrange
            container.addArrangedSubview(purchaseButton)
            
        case .expired:
            let expiredLabel = NSTextField(labelWithString: "❌ Trial expired")
            expiredLabel.font = .systemFont(ofSize: AppDesign.Font.body)
            expiredLabel.textColor = .systemRed
            container.addArrangedSubview(expiredLabel)
            
            let purchaseButton = NSButton()
            purchaseButton.title = "Purchase Now (€6)"
            purchaseButton.bezelStyle = .rounded
            purchaseButton.target = self
            purchaseButton.action = #selector(showPurchaseWindow)
            purchaseButton.contentTintColor = .systemRed
            container.addArrangedSubview(purchaseButton)
            
        case .purchased:
            let thanksLabel = NSTextField(labelWithString: "✓ Lifetime Access")
            thanksLabel.font = .systemFont(ofSize: AppDesign.Font.body, weight: .medium)
            thanksLabel.textColor = .systemGreen
            container.addArrangedSubview(thanksLabel)
            
            let thankYou = NSTextField(labelWithString: "Thank you for your support!")
            thankYou.font = .systemFont(ofSize: AppDesign.Font.caption)
            thankYou.textColor = .secondaryLabelColor
            container.addArrangedSubview(thankYou)
        }
        
        return container
    }
    
    @objc private func showPurchaseWindow() {
        if let appDelegate = NSApp.delegate as? AppDelegate {
            appDelegate.showPaywall()
        }
    }
    
    #if DEBUG
    private func createDebugControlsRow() -> NSView {
        let container = NSStackView()
        container.orientation = .vertical
        container.spacing = AppDesign.Spacing.sm
        container.alignment = .leading

        let infoLabel = NSTextField(labelWithString: "Debug Mode Only")
        infoLabel.font = .systemFont(ofSize: 10)
        infoLabel.textColor = .tertiaryLabelColor
        container.addArrangedSubview(infoLabel)
        
        // Button row
        let buttonRow = NSStackView()
        buttonRow.orientation = .horizontal
        buttonRow.spacing = AppDesign.Spacing.sm
        buttonRow.alignment = .centerY
        
        let resetButton = NSButton()
        resetButton.title = "Reset Trial"
        resetButton.bezelStyle = .rounded
        resetButton.controlSize = .small
        resetButton.target = self
        resetButton.action = #selector(debugResetTrial)
        buttonRow.addArrangedSubview(resetButton)
        
        let expireButton = NSButton()
        expireButton.title = "Expire Trial"
        expireButton.bezelStyle = .rounded
        expireButton.controlSize = .small
        expireButton.target = self
        expireButton.action = #selector(debugExpireTrial)
        buttonRow.addArrangedSubview(expireButton)
        
        let clearButton = NSButton()
        clearButton.title = "Clear Data"
        clearButton.bezelStyle = .rounded
        clearButton.controlSize = .small
        clearButton.target = self
        clearButton.action = #selector(debugClearData)
        buttonRow.addArrangedSubview(clearButton)
        
        let stateButton = NSButton()
        stateButton.title = "Show State"
        stateButton.bezelStyle = .rounded
        stateButton.controlSize = .small
        stateButton.target = self
        stateButton.action = #selector(debugShowState)
        buttonRow.addArrangedSubview(stateButton)
        
        let delCollButton = NSButton()
        delCollButton.title = "Del Collections"
        delCollButton.bezelStyle = .rounded
        delCollButton.controlSize = .small
        delCollButton.target = self
        delCollButton.action = #selector(debugDeleteCollections)
        buttonRow.addArrangedSubview(delCollButton)
        
        container.addArrangedSubview(buttonRow)
        
        let helpLabel = NSTextField(wrappingLabelWithString: "Tip: After clearing data, quit (Cmd+Q) and restart the app")
        helpLabel.font = .systemFont(ofSize: 10)
        helpLabel.textColor = .tertiaryLabelColor
        helpLabel.maximumNumberOfLines = 2
        helpLabel.widthAnchor.constraint(equalToConstant: 450).isActive = true
        container.addArrangedSubview(helpLabel)
        
        return container
    }
    
    @objc private func debugResetTrial() {
        TrialManager.shared.resetTrial()
        TrialManager.shared.debugOverrideTrialExpired = nil
        TrialManager.shared.debugBypassPaywall = nil
        TrialManager.shared.debugSimulatePurchase = nil
        
        let alert = NSAlert()
        alert.messageText = "✅ Trial Reset"
        alert.informativeText = "Trial reset to 7 days. App will work normally."
        alert.alertStyle = .informational
        alert.addButton(withTitle: "OK")
        alert.runModal()
        
        setupUI()
    }
    
    @objc private func debugExpireTrial() {
        UserDefaults.standard.set(false, forKey: "has_verified_purchase")
        TrialManager.shared.debugSimulatePurchase = false
        TrialManager.shared.debugOverrideTrialExpired = true
        
        let alert = NSAlert()
        alert.messageText = "⏰ Trial Expired"
        alert.informativeText = "Trial expired. Close this and press Cmd+Shift+V to see the paywall."
        alert.alertStyle = .warning
        alert.addButton(withTitle: "OK")
        alert.runModal()
        
        setupUI()
    }
    
    @objc private func debugClearData() {
        TrialManager.shared.clearAllData()
        TrialManager.shared.debugOverrideTrialExpired = nil
        TrialManager.shared.debugBypassPaywall = nil
        TrialManager.shared.debugSimulatePurchase = nil
        
        Task {
            await clearStoreKitTestTransactions()
        }
        
        let alert = NSAlert()
        alert.messageText = "🧹 All Data Cleared"
        alert.informativeText = "All data cleared. Quit (Cmd+Q) and restart the app for a fresh start."
        alert.alertStyle = .informational
        alert.addButton(withTitle: "OK")
        alert.runModal()
        
        setupUI()
    }
    
    @objc private func debugShowState() {
        let hasPurchase = UserDefaults.standard.bool(forKey: "has_verified_purchase")
        let firstLaunchTimestamp = UserDefaults.standard.object(forKey: "trial_first_launch_date") as? TimeInterval
        let firstLaunch = firstLaunchTimestamp != nil ? Date(timeIntervalSince1970: firstLaunchTimestamp!) : nil
        let debugExpired = TrialManager.shared.debugOverrideTrialExpired
        let debugBypass = TrialManager.shared.debugBypassPaywall
        let debugSimulate = TrialManager.shared.debugSimulatePurchase
        let trialStatus = TrialManager.shared.getTrialStatus()
        
        let info = """
        has_verified_purchase: \(hasPurchase)
        firstLaunchDate: \(firstLaunch?.description ?? "nil")
        
        Debug Flags:
        - debugExpired: \(debugExpired?.description ?? "nil")
        - debugBypass: \(debugBypass?.description ?? "nil")
        - debugSimulate: \(debugSimulate?.description ?? "nil")
        
        Status: \(trialStatus)
        Show Paywall: \(TrialManager.shared.shouldShowPaywall())
        """
        
        let alert = NSAlert()
        alert.messageText = "🔍 Debug State"
        alert.informativeText = info
        alert.alertStyle = .informational
        alert.addButton(withTitle: "OK")
        alert.runModal()
    }
    
    @objc private func debugDeleteCollections() {
        guard let appDelegate = NSApp.delegate as? AppDelegate,
              let manager = appDelegate.clipboardManager else { return }
        
        let collections = manager.getCollections()
        let custom = collections.filter { $0.id != "pinned" }
        
        for collection in custom {
            manager.deleteCollection(id: collection.id)
        }
        
        let alert = NSAlert()
        alert.messageText = "Collections Deleted"
        alert.informativeText = "Deleted \(custom.count) custom collection(s). Only 'Pinned' remains."
        alert.alertStyle = .informational
        alert.addButton(withTitle: "OK")
        alert.runModal()
    }
    
    private func clearStoreKitTestTransactions() async {
        Logger.log("Clearing StoreKit test transactions...", category: Logger.general)
        
        for await result in Transaction.currentEntitlements {
            if case .verified(let transaction) = result {
                Logger.log("Finishing test transaction: \(transaction.productID)", category: Logger.general)
                await transaction.finish()
            }
        }
        
        for await result in Transaction.all {
            if case .verified(let transaction) = result {
                Logger.log("Finishing historical transaction: \(transaction.productID)", category: Logger.general)
                await transaction.finish()
            }
        }
        
        Logger.log("All test transactions cleared", category: Logger.general)
    }
    #endif
    
    // MARK: - Actions
    
    @objc private func saveShortcut() {
        let endTimer = Logger.startTiming("Save Preferences", category: Logger.preferences)
        let newShortcut = shortcutComboBox.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        Logger.log("Saving new app shortcut: \(newShortcut)", category: Logger.ui)

        guard KeyboardShortcut.parseHotKey(from: newShortcut) != nil else {
            let alert = NSAlert()
            alert.messageText = "Invalid Shortcut"
            alert.informativeText = "Please use at least one modifier key (⌘, ⌃, ⌥, ⇧) and a supported key such as A-Z, 0-9, arrows, Space, Return, or F1-F12."
            alert.alertStyle = .warning
            alert.addButton(withTitle: "OK")
            alert.runModal()
            endTimer()
            return
        }
        
        UserDefaults.standard.appShortcut = newShortcut
        
        if let pinComboBox {
            UserDefaults.standard.pinShortcut = pinComboBox.stringValue
        }
        if let unpinComboBox {
            UserDefaults.standard.unpinShortcut = unpinComboBox.stringValue
        }
        if let editComboBox {
            UserDefaults.standard.editShortcut = editComboBox.stringValue
        }
        
        // Verify it was saved
        let savedShortcut = UserDefaults.standard.appShortcut
        Logger.log("Verified saved shortcut from UserDefaults: \(savedShortcut)", category: Logger.ui)
        
        Logger.log("Preferences saved, calling reregisterHotKey", category: Logger.ui)
        
        // Re-register the hotkey with the new shortcut
        if let appDelegate = NSApp.delegate as? AppDelegate {
            appDelegate.reregisterHotKey()
        } else {
            Logger.log("Failed to get AppDelegate reference", level: .error, category: Logger.ui)
        }

        stopShortcutRecording()
        
        // Close the preferences window
        view.window?.close()
        endTimer()
    }
    
    @objc private func cancelSettings() {
        Logger.log("Preferences cancelled", category: Logger.ui)
        stopShortcutRecording()
        
        // Close the preferences window without saving
        view.window?.close()
    }

    @objc private func toggleShortcutRecording() {
        if isRecordingShortcut {
            stopShortcutRecording()
        } else {
            startShortcutRecording()
        }
    }

    private func startShortcutRecording() {
        stopShortcutRecording()
        isRecordingShortcut = true
        recordShortcutButton.title = "Press keys..."

        shortcutKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self = self else { return event }

            if let formattedShortcut = KeyboardShortcut.formatShortcut(from: event) {
                self.shortcutComboBox.stringValue = formattedShortcut
                Logger.log("Recorded shortcut: \(formattedShortcut)", category: Logger.ui)
            } else {
                NSSound.beep()
            }

            self.stopShortcutRecording()
            return nil
        }
    }

    private func stopShortcutRecording() {
        isRecordingShortcut = false
        recordShortcutButton.title = "Record Shortcut"

        if let monitor = shortcutKeyMonitor {
            NSEvent.removeMonitor(monitor)
            shortcutKeyMonitor = nil
        }
    }

    deinit {
        stopShortcutRecording()
    }
    
    @objc private func toggleLaunchAtLogin() {
        let enabled = launchAtLoginToggle.state == .on
        setLaunchAtLogin(enabled: enabled)
    }
    
    @objc private func toggleCloseOnCopy() {
        let enabled = closeOnCopyToggle.state == .on
        UserDefaults.standard.closeAppOnCopy = enabled
        Logger.log("Close on copy \(enabled ? "enabled" : "disabled")", category: Logger.ui)
    }
    
    @objc private func toggleHapticFeedback() {
        let disabled = disableHapticFeedbackToggle.state == .on
        UserDefaults.standard.disableHapticFeedback = disabled
        Logger.log("Haptic feedback \(disabled ? "disabled" : "enabled")", category: Logger.ui)
    }
    
    @objc private func imageSizeChanged() {
        let size = Int(maxImageSizeSlider.doubleValue)
        maxImageSizeLabel.stringValue = "\(size) px"
        UserDefaults.standard.maxImageSize = size
    }

    
    private func getLaunchAtLoginState() -> Bool {
        if let cachedStatus = Self.launchAtLoginStatusCache {
            return cachedStatus
        }

        var resolvedState = UserDefaults.standard.launchAtLoginEnabled

        // Query system status once per app session, then cache and persist.
        if #available(macOS 13.0, *), !Self.didAttemptLaunchAtLoginStatusSync {
            Self.didAttemptLaunchAtLoginStatusSync = true
            let systemStatus = SMAppService.mainApp.status
            resolvedState = (systemStatus == .enabled)
            UserDefaults.standard.launchAtLoginEnabled = resolvedState
        }

        Self.launchAtLoginStatusCache = resolvedState
        return resolvedState
    }
    
    private func setLaunchAtLogin(enabled: Bool) {
        if #available(macOS 13.0, *) {
            do {
                if enabled {
                    if SMAppService.mainApp.status == .enabled {
                        Logger.log("Launch at login already enabled", category: Logger.ui)
                    } else {
                        try SMAppService.mainApp.register()
                        Logger.log("Launch at login enabled", category: Logger.ui)
                    }
                } else {
                    try SMAppService.mainApp.unregister()
                    Logger.log("Launch at login disabled", category: Logger.ui)
                }
                UserDefaults.standard.launchAtLoginEnabled = enabled
                Self.launchAtLoginStatusCache = enabled
                Self.didAttemptLaunchAtLoginStatusSync = true
            } catch {
                Logger.logError(error, message: "Failed to toggle launch at login", category: Logger.ui)
                // Revert toggle to last known persisted state on failure.
                launchAtLoginToggle.state = getLaunchAtLoginState() ? .on : .off
            }
        } else {
            UserDefaults.standard.launchAtLoginEnabled = false
            Self.launchAtLoginStatusCache = false
            Self.didAttemptLaunchAtLoginStatusSync = true
            launchAtLoginToggle.state = .off
        }
    }
}
