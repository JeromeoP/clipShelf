import Cocoa
import ServiceManagement
import ObjectiveC

// Note: Using hashValue of strings for associated object keys to avoid unsafe pointer warnings

class PreferencesViewController: NSViewController {
    private let shortcutComboBox = NSComboBox()
    private let saveButton = NSButton()
    private let launchAtLoginCheckbox = NSButton(checkboxWithTitle: "Launch at login", target: nil, action: nil)
    private let closeOnCopyCheckbox = NSButton(checkboxWithTitle: "Close app on copy", target: nil, action: nil)
    private let stackView = NSStackView()
    private let maxImageSizeSlider = NSSlider()
    private let maxImageSizeLabel = NSTextField(labelWithString: "")
    private let disableHapticFeedbackCheckbox = NSButton(checkboxWithTitle: "Disable haptic feedback (sounds)", target: nil, action: nil)
    
    override func loadView() {
        Logger.log("Loading preferences view", category: Logger.ui)
        self.view = NSView()
        setupUI()
    }

    private func setupUI() {
        Logger.log("Setting up preferences UI", category: Logger.ui)
        
        // Main container with better padding following Apple HIG
        let containerView = NSView()
        containerView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(containerView)
        
        // Main stack view for vertical layout with better spacing
        stackView.orientation = .vertical
        stackView.alignment = .leading
        stackView.spacing = 28 // Tighter spacing for better visual grouping
        stackView.edgeInsets = NSEdgeInsets(top: 36, left: 44, bottom: 36, right: 44)
        stackView.translatesAutoresizingMaskIntoConstraints = false
        containerView.addSubview(stackView)

        // Set accessibility for main view
        view.setAccessibilityRole(.group)
        view.setAccessibilityLabel("Preferences")
        view.setAccessibilityHelp("Configure application settings")

        // Constraints
        NSLayoutConstraint.activate([
            containerView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            containerView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            containerView.topAnchor.constraint(equalTo: view.topAnchor),
            containerView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            
            stackView.leadingAnchor.constraint(equalTo: containerView.leadingAnchor),
            stackView.trailingAnchor.constraint(equalTo: containerView.trailingAnchor),
            stackView.topAnchor.constraint(equalTo: containerView.topAnchor),
        ])
        
        // Button container constraints (needed before constraining stack view bottom)
        let buttonContainer = NSStackView()
        buttonContainer.orientation = .horizontal
        buttonContainer.alignment = .trailing
        buttonContainer.translatesAutoresizingMaskIntoConstraints = false
        containerView.addSubview(buttonContainer)

        // Save button with enhanced modern styling
        saveButton.title = "Save"
        saveButton.bezelStyle = .rounded
        saveButton.keyEquivalent = "\r"
        saveButton.target = self
        saveButton.action = #selector(saveShortcut)
        saveButton.font = .systemFont(ofSize: 14, weight: .semibold)
        saveButton.contentTintColor = .controlAccentColor
        buttonContainer.addArrangedSubview(saveButton)

        saveButton.setAccessibilityRole(.button)
        saveButton.setAccessibilityLabel("Save preferences")
        saveButton.setAccessibilityHelp("Save all preference changes")

        // Button container constraints
        NSLayoutConstraint.activate([
            buttonContainer.trailingAnchor.constraint(equalTo: containerView.trailingAnchor, constant: -44),
            buttonContainer.bottomAnchor.constraint(equalTo: containerView.bottomAnchor, constant: -36),
        ])
        
        // Constrain stack view bottom to be above button container with spacing
        NSLayoutConstraint.activate([
            stackView.bottomAnchor.constraint(lessThanOrEqualTo: buttonContainer.topAnchor, constant: -28),
        ])

        // Keyboard Shortcuts section - Enhanced design with beautiful card container
        let shortcutsTitle = createSectionTitle("Keyboard Shortcuts")
        stackView.addArrangedSubview(shortcutsTitle)
        shortcutsTitle.setAccessibilityRole(.staticText)
        shortcutsTitle.setAccessibilityLabel("Keyboard Shortcuts section")
        
        // Create a beautiful card container for shortcuts with subtle background
        let shortcutsCard = NSView()
        shortcutsCard.wantsLayer = true
        shortcutsCard.layer?.backgroundColor = NSColor.controlBackgroundColor.cgColor
        shortcutsCard.layer?.cornerRadius = 10
        shortcutsCard.translatesAutoresizingMaskIntoConstraints = false
        
        // Subtle shadow for depth
        shortcutsCard.shadow = NSShadow()
        shortcutsCard.shadow?.shadowBlurRadius = 8
        shortcutsCard.shadow?.shadowColor = NSColor.black.withAlphaComponent(0.1)
        shortcutsCard.shadow?.shadowOffset = NSSize(width: 0, height: -1)
        
        let shortcutsCardContent = NSStackView()
        shortcutsCardContent.orientation = .vertical
        shortcutsCardContent.spacing = 20
        shortcutsCardContent.alignment = .leading
        shortcutsCardContent.edgeInsets = NSEdgeInsets(top: 20, left: 20, bottom: 20, right: 20)
        shortcutsCardContent.translatesAutoresizingMaskIntoConstraints = false
        shortcutsCard.addSubview(shortcutsCardContent)
        
        NSLayoutConstraint.activate([
            shortcutsCardContent.leadingAnchor.constraint(equalTo: shortcutsCard.leadingAnchor),
            shortcutsCardContent.trailingAnchor.constraint(equalTo: shortcutsCard.trailingAnchor),
            shortcutsCardContent.topAnchor.constraint(equalTo: shortcutsCard.topAnchor),
            shortcutsCardContent.bottomAnchor.constraint(equalTo: shortcutsCard.bottomAnchor)
        ])
        
        // Open App shortcut - standalone with icon
        let openAppRow = createShortcutRow(
            label: "Open App",
            icon: "command.square",
            comboBox: shortcutComboBox,
            options: ["⌘ ⇧ V", "⌘ ⌥ V", "⌃ ⌥ V"],
            defaultValue: UserDefaults.standard.appShortcut
        )
        shortcutComboBox.setAccessibilityRole(.popUpButton)
        shortcutComboBox.setAccessibilityLabel("Keyboard shortcut to open the clipboard history")
        shortcutsCardContent.addArrangedSubview(openAppRow)
        
        // Elegant divider for visual separation
        let divider1 = NSView()
        divider1.wantsLayer = true
        divider1.layer?.backgroundColor = NSColor.separatorColor.withAlphaComponent(0.4).cgColor
        divider1.translatesAutoresizingMaskIntoConstraints = false
        shortcutsCardContent.addArrangedSubview(divider1)
        NSLayoutConstraint.activate([
            divider1.heightAnchor.constraint(equalToConstant: 1),
            divider1.leadingAnchor.constraint(equalTo: shortcutsCardContent.leadingAnchor),
            divider1.trailingAnchor.constraint(equalTo: shortcutsCardContent.trailingAnchor)
        ])
        
        // Pin/Unpin shortcuts - grouped horizontally for better visual balance
        let pinUnpinGroup = NSStackView()
        pinUnpinGroup.orientation = .horizontal
        pinUnpinGroup.spacing = 32
        pinUnpinGroup.alignment = .top
        pinUnpinGroup.distribution = .fillEqually
        pinUnpinGroup.translatesAutoresizingMaskIntoConstraints = false
        
        let pinShortcutComboBox = NSComboBox()
        pinShortcutComboBox.completes = false
        pinShortcutComboBox.isEditable = false
        pinShortcutComboBox.addItems(withObjectValues: ["P", "⌘ P", "⌘ ⇧ P", "⌘ ⌥ P", "⌃ P", "⌃ ⇧ P"])
        pinShortcutComboBox.stringValue = UserDefaults.standard.pinShortcut
        
        let unpinShortcutComboBox = NSComboBox()
        unpinShortcutComboBox.completes = false
        unpinShortcutComboBox.isEditable = false
        unpinShortcutComboBox.addItems(withObjectValues: ["U", "P", "⌘ P", "⌘ ⌥ P", "⌘ ⇧ P", "⌃ P", "⌃ ⇧ P"])
        unpinShortcutComboBox.stringValue = UserDefaults.standard.unpinShortcut
        
        // Pin shortcut row
        let pinRow = createShortcutRow(
            label: "Pin Item",
            icon: "pin",
            comboBox: pinShortcutComboBox,
            options: ["P", "⌘ P", "⌘ ⇧ P", "⌘ ⌥ P", "⌃ P", "⌃ ⇧ P"],
            defaultValue: UserDefaults.standard.pinShortcut,
            isCompact: true
        )
        pinShortcutComboBox.setAccessibilityRole(.popUpButton)
        pinShortcutComboBox.setAccessibilityLabel("Keyboard shortcut to pin items")
        pinUnpinGroup.addArrangedSubview(pinRow)
        
        // Unpin shortcut row
        let unpinRow = createShortcutRow(
            label: "Unpin Item",
            icon: "pin.slash",
            comboBox: unpinShortcutComboBox,
            options: ["U", "P", "⌘ P", "⌘ ⌥ P", "⌘ ⇧ P", "⌃ P", "⌃ ⇧ P"],
            defaultValue: UserDefaults.standard.unpinShortcut,
            isCompact: true
        )
        unpinShortcutComboBox.setAccessibilityRole(.popUpButton)
        unpinShortcutComboBox.setAccessibilityLabel("Keyboard shortcut to unpin items")
        pinUnpinGroup.addArrangedSubview(unpinRow)
        
        shortcutsCardContent.addArrangedSubview(pinUnpinGroup)
        
        // Store references to combo boxes
        let pinKey = UnsafeRawPointer(bitPattern: "pinShortcutComboBox".hashValue)!
        objc_setAssociatedObject(self, pinKey, pinShortcutComboBox, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        let unpinKey = UnsafeRawPointer(bitPattern: "unpinShortcutComboBox".hashValue)!
        objc_setAssociatedObject(self, unpinKey, unpinShortcutComboBox, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        
        stackView.addArrangedSubview(shortcutsCard)
        
        // General section
        let generalTitle = createSectionTitle("General")
        stackView.addArrangedSubview(generalTitle)
        generalTitle.setAccessibilityRole(.staticText)
        generalTitle.setAccessibilityLabel("General section")
        
        launchAtLoginCheckbox.target = self
        launchAtLoginCheckbox.action = #selector(toggleLaunchAtLogin)
        launchAtLoginCheckbox.state = getLaunchAtLoginState() ? .on : .off
        launchAtLoginCheckbox.font = .systemFont(ofSize: 14)
        stackView.addArrangedSubview(launchAtLoginCheckbox)
        
        launchAtLoginCheckbox.setAccessibilityRole(.checkBox)
        launchAtLoginCheckbox.setAccessibilityLabel("Launch at login")
        launchAtLoginCheckbox.setAccessibilityHelp("Automatically start Clipboard when you log in")
        
        closeOnCopyCheckbox.target = self
        closeOnCopyCheckbox.action = #selector(toggleCloseOnCopy)
        closeOnCopyCheckbox.state = UserDefaults.standard.closeAppOnCopy ? .on : .off
        closeOnCopyCheckbox.font = .systemFont(ofSize: 14)
        stackView.addArrangedSubview(closeOnCopyCheckbox)
        
        closeOnCopyCheckbox.setAccessibilityRole(.checkBox)
        closeOnCopyCheckbox.setAccessibilityLabel("Close app on copy")
        closeOnCopyCheckbox.setAccessibilityHelp("Automatically close the clipboard window after copying an item")
        
        // Image Quality section (updated)
        let imageQualityTitle = createSectionTitle("Image Quality")
        stackView.addArrangedSubview(imageQualityTitle)
        imageQualityTitle.setAccessibilityRole(.staticText)
        imageQualityTitle.setAccessibilityLabel("Image Quality section")
        
        // Image size container with better styling
        let imageSizeContainer = NSStackView()
        imageSizeContainer.orientation = .vertical
        imageSizeContainer.spacing = 8
        imageSizeContainer.alignment = .leading
        
        let imageLabelContainer = NSStackView()
        imageLabelContainer.orientation = .horizontal
        imageLabelContainer.spacing = 8
        imageLabelContainer.alignment = .centerY
        
        let imageDesc = NSTextField(labelWithString: "Maximum image size:")
        imageDesc.font = .systemFont(ofSize: 14)
        imageLabelContainer.addArrangedSubview(imageDesc)
        
        maxImageSizeLabel.font = .systemFont(ofSize: 14, weight: .semibold)
        maxImageSizeLabel.textColor = .controlAccentColor
        imageLabelContainer.addArrangedSubview(maxImageSizeLabel)
        
        imageSizeContainer.addArrangedSubview(imageLabelContainer)
        
        maxImageSizeSlider.minValue = 1200
        maxImageSizeSlider.maxValue = 8000
        maxImageSizeSlider.integerValue = UserDefaults.standard.maxImageSize
        maxImageSizeSlider.target = self
        maxImageSizeSlider.action = #selector(maxImageSizeChanged(_:))
        maxImageSizeSlider.translatesAutoresizingMaskIntoConstraints = false
        maxImageSizeSlider.widthAnchor.constraint(equalToConstant: 320).isActive = true
        updateMaxImageSizeLabel()
        imageSizeContainer.addArrangedSubview(maxImageSizeSlider)
        
        let imageSizeHelp = NSTextField(wrappingLabelWithString: "Images larger than this dimension will be resized to save storage space. The app remains fast with virtual scrolling, so you can keep higher quality images.")
        imageSizeHelp.font = .systemFont(ofSize: 12)
        imageSizeHelp.textColor = .secondaryLabelColor
        imageSizeHelp.preferredMaxLayoutWidth = 400
        imageSizeContainer.addArrangedSubview(imageSizeHelp)
        
        stackView.addArrangedSubview(imageSizeContainer)
        
        // Feedback Options Section
        let feedbackOptionsTitle = createSectionTitle("Feedback Options")
        stackView.addArrangedSubview(feedbackOptionsTitle)
        feedbackOptionsTitle.setAccessibilityRole(.staticText)
        feedbackOptionsTitle.setAccessibilityLabel("Feedback Options section")
        
        disableHapticFeedbackCheckbox.state = UserDefaults.standard.disableHapticFeedback ? .on : .off
        disableHapticFeedbackCheckbox.target = self
        disableHapticFeedbackCheckbox.action = #selector(disableHapticFeedbackChanged(_:))
        disableHapticFeedbackCheckbox.font = .systemFont(ofSize: 14)
        stackView.addArrangedSubview(disableHapticFeedbackCheckbox)
        
        disableHapticFeedbackCheckbox.setAccessibilityRole(.checkBox)
        disableHapticFeedbackCheckbox.setAccessibilityLabel("Disable haptic feedback")
        disableHapticFeedbackCheckbox.setAccessibilityHelp("When enabled, disables haptic feedback when navigating clipboard history")
        
        let feedbackHelp = NSTextField(wrappingLabelWithString: "Disables the subtle click sound when navigating through items with arrow keys")
        feedbackHelp.font = .systemFont(ofSize: 12)
        feedbackHelp.textColor = .secondaryLabelColor
        feedbackHelp.preferredMaxLayoutWidth = 400
        stackView.addArrangedSubview(feedbackHelp)
    }
    
    private func createSectionTitle(_ title: String) -> NSTextField {
        let titleField = NSTextField(labelWithString: title)
        titleField.font = .systemFont(ofSize: 17, weight: .semibold)
        titleField.textColor = .labelColor
        return titleField
    }
    
    // Create a beautifully styled shortcut row with icon and dropdown
    private func createShortcutRow(
        label: String,
        icon: String,
        comboBox: NSComboBox,
        options: [String],
        defaultValue: String,
        isCompact: Bool = false
    ) -> NSView {
        let container = NSStackView()
        container.orientation = .vertical
        container.spacing = isCompact ? 8 : 10
        container.alignment = .leading
        
        // Label and icon row
        let headerRow = NSStackView()
        headerRow.orientation = .horizontal
        headerRow.spacing = 8
        headerRow.alignment = .centerY
        
        // Icon
        if let iconImage = NSImage(systemSymbolName: icon, accessibilityDescription: label) {
            let iconView = NSImageView(image: iconImage)
            iconView.contentTintColor = .controlAccentColor
            iconView.imageScaling = .scaleProportionallyUpOrDown
            iconView.translatesAutoresizingMaskIntoConstraints = false
            iconView.widthAnchor.constraint(equalToConstant: 16).isActive = true
            iconView.heightAnchor.constraint(equalToConstant: 16).isActive = true
            headerRow.addArrangedSubview(iconView)
        }
        
        // Label
        let labelField = NSTextField(labelWithString: label)
        labelField.font = .systemFont(ofSize: isCompact ? 13 : 14, weight: .medium)
        labelField.textColor = .labelColor
        headerRow.addArrangedSubview(labelField)
        
        container.addArrangedSubview(headerRow)
        
        // Enhanced dropdown styling with modern Apple design
        comboBox.completes = false
        comboBox.isEditable = false
        comboBox.removeAllItems()
        comboBox.addItems(withObjectValues: options)
        comboBox.stringValue = defaultValue
        comboBox.font = .systemFont(ofSize: 13, weight: .medium)
        comboBox.translatesAutoresizingMaskIntoConstraints = false
        
        // Modern styling - use system styling with subtle enhancements
        if #available(macOS 11.0, *) {
            comboBox.controlSize = .regular
        }
        
        // Clean, modern appearance
        comboBox.focusRingType = .none
        comboBox.widthAnchor.constraint(equalToConstant: isCompact ? 140 : 180).isActive = true
        comboBox.heightAnchor.constraint(equalToConstant: 26).isActive = true // Consistent height
        
        container.addArrangedSubview(comboBox)
        
        return container
    }

    @objc private func saveShortcut() {
        let shortcut = shortcutComboBox.stringValue
        guard !shortcut.isEmpty else {
            Logger.log("Attempted to save empty shortcut", level: .error, category: Logger.ui)
            showError(message: "Please select a keyboard shortcut.")
            return
        }

        Logger.log("Saving new shortcut: \(shortcut)", category: Logger.ui)
        UserDefaults.standard.appShortcut = shortcut
        NotificationCenter.default.post(name: .shortcutUpdated, object: shortcut)
        
        // Save pin/unpin shortcuts
        let pinKey = UnsafeRawPointer(bitPattern: "pinShortcutComboBox".hashValue)!
        if let pinComboBox = objc_getAssociatedObject(self, pinKey) as? NSComboBox {
            UserDefaults.standard.pinShortcut = pinComboBox.stringValue
            Logger.log("Saving pin shortcut: \(pinComboBox.stringValue)", category: Logger.ui)
        }
        
        let unpinKey = UnsafeRawPointer(bitPattern: "unpinShortcutComboBox".hashValue)!
        if let unpinComboBox = objc_getAssociatedObject(self, unpinKey) as? NSComboBox {
            UserDefaults.standard.unpinShortcut = unpinComboBox.stringValue
            Logger.log("Saving unpin shortcut: \(unpinComboBox.stringValue)", category: Logger.ui)
        }
        
        // Close the settings window
        view.window?.close()
    }

    private func showError(message: String) {
        Logger.log("Showing error: \(message)", level: .error, category: Logger.ui)
        let alert = NSAlert()
        alert.messageText = "Error"
        alert.informativeText = message
        alert.alertStyle = .warning
        alert.runModal()
    }
    
    @objc private func toggleLaunchAtLogin() {
        let shouldLaunch = launchAtLoginCheckbox.state == .on
        
        if #available(macOS 13.0, *) {
            do {
                if shouldLaunch {
                    try SMAppService.mainApp.register()
                    Logger.log("Registered app for launch at login", category: Logger.ui)
                } else {
                    try SMAppService.mainApp.unregister()
                    Logger.log("Unregistered app from launch at login", category: Logger.ui)
                }
                UserDefaults.standard.set(shouldLaunch, forKey: "LaunchAtLogin")
            } catch {
                Logger.logError(error, message: "Failed to toggle launch at login", category: Logger.ui)
                showError(message: "Failed to change launch at login setting: \(error.localizedDescription)")
                // Revert checkbox state
                launchAtLoginCheckbox.state = shouldLaunch ? .off : .on
            }
        } else {
            // Fallback for older macOS versions
            UserDefaults.standard.set(shouldLaunch, forKey: "LaunchAtLogin")
            Logger.log("Saved launch at login preference (legacy)", category: Logger.ui)
        }
    }
    
    private func getLaunchAtLoginState() -> Bool {
        if #available(macOS 13.0, *) {
            return SMAppService.mainApp.status == .enabled
        } else {
            return UserDefaults.standard.bool(forKey: "LaunchAtLogin")
        }
    }
    
    @objc private func maxImageSizeChanged(_ sender: NSSlider) {
        let value = sender.integerValue
        UserDefaults.standard.maxImageSize = value
        updateMaxImageSizeLabel()
        Logger.log("Max image size updated to: \(value)px", category: Logger.ui)
    }
    
    @objc private func toggleCloseOnCopy() {
        let isEnabled = closeOnCopyCheckbox.state == .on
        UserDefaults.standard.closeAppOnCopy = isEnabled
        UserDefaults.standard.synchronize() // Force immediate write
        Logger.log("Close app on copy: \(isEnabled)", category: Logger.ui)
    }
    
    @objc private func disableHapticFeedbackChanged(_ sender: NSButton) {
        let isDisabled = sender.state == .on
        UserDefaults.standard.disableHapticFeedback = isDisabled
        UserDefaults.standard.synchronize() // Force immediate write
        Logger.log("Haptic feedback disabled: \(isDisabled)", category: Logger.ui)
    }
    
    private func updateMaxImageSizeLabel() {
        let value = maxImageSizeSlider.integerValue
        maxImageSizeLabel.stringValue = "\(value)px"
    }
}

