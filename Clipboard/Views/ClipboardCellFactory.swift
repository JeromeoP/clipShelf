import Cocoa
import UniformTypeIdentifiers

/// Custom view that captures all mouse events for gesture recognition
private class ClickableTextView: NSView {
    override var acceptsFirstResponder: Bool { true }
    
    override func hitTest(_ point: NSPoint) -> NSView? {
        bounds.contains(point) ? self : nil
    }
    
    override func mouseDown(with event: NSEvent) {
        super.mouseDown(with: event)
    }
    
    override func accessibilityRole() -> NSAccessibility.Role? { .button }
    override func isAccessibilityElement() -> Bool { true }
}

/// Factory for creating clipboard table view cells
final class ClipboardCellFactory {
    weak var target: AnyObject?
    
    init(target: AnyObject) {
        self.target = target
    }
    
    func createSectionHeader(title: String, systemSymbol: String) -> NSView {
        let container = NSView()
        
        let header = NSStackView()
        header.orientation = .horizontal
        header.alignment = .centerY
        header.spacing = 10 // Slightly more spacing for better visual hierarchy
        header.translatesAutoresizingMaskIntoConstraints = false
        
        let icon = NSImageView(image: NSImage(systemSymbolName: systemSymbol, accessibilityDescription: title) ?? NSImage())
        // Enhanced icon styling with better visual weight
        icon.contentTintColor = .secondaryLabelColor
        icon.imageScaling = .scaleProportionallyUpOrDown
        
        let label = NSTextField(labelWithString: title)
        // Enhanced typography for section headers
        label.font = .systemFont(ofSize: NSFont.smallSystemFontSize + 1, weight: .semibold)
        label.textColor = .secondaryLabelColor
        
        header.addArrangedSubview(icon)
        header.addArrangedSubview(label)
        
        container.setAccessibilityRole(.group)
        container.setAccessibilityLabel("\(title) section")
        
        container.addSubview(header)
        // Enhanced padding for section headers
        NSLayoutConstraint.activate([
            header.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 14),
            header.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -14),
            header.topAnchor.constraint(equalTo: container.topAnchor, constant: AppDesign.Spacing.xs),
            header.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -AppDesign.Spacing.xxs)
        ])
        
        return container
    }
    
    func createDivider() -> NSView {
        let container = NSView()
        let divider = NSBox()
        divider.boxType = .separator
        divider.translatesAutoresizingMaskIntoConstraints = false
        // Enhanced divider styling for subtle separation
        divider.fillColor = .separatorColor
        divider.borderColor = .clear
        container.addSubview(divider)
        NSLayoutConstraint.activate([
            divider.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 14),
            divider.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -14),
            divider.centerYAnchor.constraint(equalTo: container.centerYAnchor),
            divider.heightAnchor.constraint(equalToConstant: 1)
        ])
        return container
    }
    
    func createEmptyState(isSearching: Bool) -> NSView {
        let container = NSView()
        
        let stackView = NSStackView()
        stackView.orientation = .vertical
        stackView.spacing = AppDesign.Spacing.lg // Enhanced spacing for better visual hierarchy
        stackView.alignment = .centerX
        stackView.translatesAutoresizingMaskIntoConstraints = false

        let symbolName = isSearching ? "magnifyingglass" : "clipboard"
        let symbolDesc = isSearching ? "No results" : "Empty clipboard"
        let symbolImage = NSImage(systemSymbolName: symbolName, accessibilityDescription: symbolDesc) ?? NSImage()
        let imageView = NSImageView(image: symbolImage)
        // Enhanced icon styling with better visual weight
        imageView.contentTintColor = .quaternaryLabelColor
        imageView.translatesAutoresizingMaskIntoConstraints = false
        
        let messageLabel = NSTextField(labelWithString: isSearching ? "No Results" : "No Clipboard History")
        // Enhanced typography for empty state
        messageLabel.font = .systemFont(ofSize: NSFont.systemFontSize + 3, weight: .medium)
        messageLabel.textColor = .secondaryLabelColor
        messageLabel.alignment = .center
        
        let descriptionLabel = NSTextField(wrappingLabelWithString: isSearching ? "Try a different search term" : "Copy text or images to see them appear here")
        descriptionLabel.font = .systemFont(ofSize: NSFont.smallSystemFontSize + 1)
        descriptionLabel.textColor = .tertiaryLabelColor
        descriptionLabel.alignment = .center
        descriptionLabel.maximumNumberOfLines = 2

        stackView.addArrangedSubview(imageView)
        stackView.addArrangedSubview(messageLabel)
        stackView.addArrangedSubview(descriptionLabel)
        
        container.setAccessibilityRole(.staticText)
        container.setAccessibilityLabel(isSearching ? "No search results" : "No clipboard history. Copy text or images to see them here.")
        
        container.addSubview(stackView)
        NSLayoutConstraint.activate([
            // Larger icon for better visual impact
            imageView.widthAnchor.constraint(equalToConstant: 56),
            imageView.heightAnchor.constraint(equalToConstant: 56),
            stackView.centerXAnchor.constraint(equalTo: container.centerXAnchor),
            stackView.centerYAnchor.constraint(equalTo: container.centerYAnchor)
        ])
        
        return container
    }
    
    func createItemCell(
        for item: ClipboardItem,
        isPinned: Bool,
        pinTag: Int,
        onCopy: Selector,
        onPin: Selector,
        pinLabel: String? = nil,
        onEditLabel: Selector? = nil
    ) -> NSView {
        // Main container view
        let containerView = NSView()
        containerView.wantsLayer = true
        
        // Enhanced corner radius for modern Apple design (8pt for better visual appeal)
        containerView.layer?.cornerRadius = AppDesign.CornerRadius.sm
        containerView.layer?.masksToBounds = false
        
        // Subtle shadow for depth (only when not selected)
        containerView.shadow = NSShadow()
        containerView.shadow?.shadowBlurRadius = 4
        containerView.shadow?.shadowColor = NSColor.black.withAlphaComponent(0.06)
        containerView.shadow?.shadowOffset = NSSize(width: 0, height: 1)
        
        let contentContainer = NSView()
        contentContainer.translatesAutoresizingMaskIntoConstraints = false
        containerView.addSubview(contentContainer)

        switch item {
        case .text(let text):
            // Use a clickable view wrapper to ensure double-clicks work
            let clickableWrapper = ClickableTextView()
            clickableWrapper.translatesAutoresizingMaskIntoConstraints = false
            
            let textField = TruncatedTextField(labelWithString: text)
            // Enhanced typography: slightly larger for better readability
            textField.font = .systemFont(ofSize: NSFont.systemFontSize + 0.5, weight: .regular)
            textField.textColor = .labelColor
            textField.backgroundColor = .clear
            textField.isBordered = false
            textField.isSelectable = false // Disable selection to prevent text expansion on click
            textField.isEditable = false
            textField.translatesAutoresizingMaskIntoConstraints = false
            // Tooltip is set automatically by TruncatedTextField to show full text
            textField.maximumNumberOfLines = 3
            textField.lineBreakMode = .byTruncatingTail
            textField.alignment = .left
            // Make text field completely non-interactive so events pass through to wrapper
            textField.refusesFirstResponder = true
            
            clickableWrapper.addSubview(textField)
            contentContainer.addSubview(clickableWrapper)
            
            let detectedColor = ColorDetector.detectColor(in: text)
            let textLeading: NSLayoutAnchor<NSLayoutXAxisAnchor>
            
            if let color = detectedColor {
                let swatch = NSView()
                swatch.wantsLayer = true
                swatch.layer?.backgroundColor = color.cgColor
                swatch.layer?.cornerRadius = 4
                swatch.layer?.borderWidth = 1
                swatch.layer?.borderColor = NSColor.separatorColor.cgColor
                swatch.translatesAutoresizingMaskIntoConstraints = false
                clickableWrapper.addSubview(swatch)
                
                let swatchSize: CGFloat = 18
                NSLayoutConstraint.activate([
                    swatch.leadingAnchor.constraint(equalTo: clickableWrapper.leadingAnchor),
                    swatch.centerYAnchor.constraint(equalTo: textField.firstBaselineAnchor, constant: -4),
                    swatch.widthAnchor.constraint(equalToConstant: swatchSize),
                    swatch.heightAnchor.constraint(equalToConstant: swatchSize),
                ])
                textLeading = swatch.trailingAnchor
            } else {
                textLeading = clickableWrapper.leadingAnchor
            }
            
            NSLayoutConstraint.activate([
                clickableWrapper.leadingAnchor.constraint(equalTo: contentContainer.leadingAnchor),
                clickableWrapper.trailingAnchor.constraint(equalTo: contentContainer.trailingAnchor),
                clickableWrapper.topAnchor.constraint(equalTo: contentContainer.topAnchor),
                clickableWrapper.bottomAnchor.constraint(equalTo: contentContainer.bottomAnchor),
                
                textField.leadingAnchor.constraint(equalTo: textLeading, constant: detectedColor != nil ? AppDesign.Spacing.xs : 0),
                textField.trailingAnchor.constraint(equalTo: clickableWrapper.trailingAnchor),
                textField.topAnchor.constraint(equalTo: clickableWrapper.topAnchor),
                textField.bottomAnchor.constraint(equalTo: clickableWrapper.bottomAnchor)
            ])
            
            // Add gesture to the wrapper
            let textDoubleClick = NSClickGestureRecognizer(target: target, action: #selector(ClipboardWindowController.handleCellDoubleClick(_:)))
            textDoubleClick.numberOfClicksRequired = 2
            textDoubleClick.delaysPrimaryMouseButtonEvents = false
            clickableWrapper.addGestureRecognizer(textDoubleClick)
            objc_setAssociatedObject(clickableWrapper, "pinTag", NSNumber(value: pinTag), .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
            
            // Set tooltip on wrapper to show full text
            clickableWrapper.toolTip = text
            
        case .url(let urlString, let metadata):
            createURLCell(urlString: urlString, metadata: metadata, in: contentContainer, pinTag: pinTag)
            
        case .file(let fileURL, let metadata):
            createFileCell(fileURL: fileURL, metadata: metadata, in: contentContainer, pinTag: pinTag)
            
        case .richText(let data):
            createRichTextCell(data: data, in: contentContainer, pinTag: pinTag)
            
        case .code(let code, let metadata):
            createCodeCell(code: code, language: metadata?.language, in: contentContainer, pinTag: pinTag)
            
        case .image(let imageData):
            if let image = NSImage(data: imageData) {
                let imageView = NSImageView(image: image)
                imageView.imageScaling = .scaleProportionallyDown
                imageView.imageAlignment = .alignTopLeft
                imageView.wantsLayer = true
                imageView.translatesAutoresizingMaskIntoConstraints = false
                imageView.setContentCompressionResistancePriority(.defaultLow, for: .vertical)
                contentContainer.addSubview(imageView)
                NSLayoutConstraint.activate([
                    imageView.leadingAnchor.constraint(equalTo: contentContainer.leadingAnchor),
                    imageView.trailingAnchor.constraint(equalTo: contentContainer.trailingAnchor),
                    imageView.topAnchor.constraint(equalTo: contentContainer.topAnchor),
                    imageView.bottomAnchor.constraint(equalTo: contentContainer.bottomAnchor),
                ])
                
                addDoubleClickGesture(to: imageView, pinTag: pinTag)
                
                let hoverTracking = NSTrackingArea(
                    rect: .zero,
                    options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect],
                    owner: target,
                    userInfo: ["imageView": imageView, "imageData": imageData]
                )
                imageView.addTrackingArea(hoverTracking)
            }
        }

        // Action buttons — pinned to trailing edge so they always align across rows
        let buttonSize: CGFloat = 28
        let buttonGap: CGFloat = AppDesign.Spacing.xs
        
        guard let copyImage = NSImage(systemSymbolName: "doc.on.clipboard", accessibilityDescription: "Copy") else {
            Logger.log("Failed to create copy button image", level: .error, category: Logger.ui)
            let copyButton = NSButton(title: "Copy", target: target, action: onCopy)
            copyButton.tag = pinTag
            return copyButton
        }
        let copyButton = NSButton(image: copyImage, target: target, action: onCopy)
        copyButton.bezelStyle = .inline
        copyButton.isBordered = false
        copyButton.translatesAutoresizingMaskIntoConstraints = false
        copyButton.tag = pinTag
        copyButton.toolTip = "Copy to clipboard"
        copyButton.setAccessibilityLabel("Copy to clipboard")
        copyButton.contentTintColor = .secondaryLabelColor
        copyButton.wantsLayer = true
        containerView.addSubview(copyButton)
        
        let copyTracking = NSTrackingArea(
            rect: .zero,
            options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect],
            owner: target,
            userInfo: ["button": copyButton]
        )
        copyButton.addTrackingArea(copyTracking)

        let pinButton = createPinButton(for: item, isPinned: isPinned, pinTag: pinTag, action: onPin)
        pinButton.translatesAutoresizingMaskIntoConstraints = false
        containerView.addSubview(pinButton)

        // Tag button for editing label on pinned items
        var tagButton: NSButton?
        if isPinned, let onEditLabel {
            let symbolName = pinLabel != nil ? "tag.fill" : "tag"
            if let tagImage = NSImage(systemSymbolName: symbolName, accessibilityDescription: "Edit label") {
                let btn = NSButton(image: tagImage, target: target, action: onEditLabel)
                btn.bezelStyle = .inline
                btn.isBordered = false
                btn.translatesAutoresizingMaskIntoConstraints = false
                btn.tag = pinTag
                btn.toolTip = pinLabel ?? "Add label"
                btn.setAccessibilityLabel("Edit label")
                btn.contentTintColor = .tertiaryLabelColor
                containerView.addSubview(btn)
                tagButton = btn
            }
        }

        let padding: CGFloat = 14
        let verticalPadding: CGFloat = 7
        
        var labelView: NSTextField?
        if let pinLabel, !pinLabel.isEmpty {
            let label = NSTextField(labelWithString: pinLabel)
            label.font = .systemFont(ofSize: NSFont.smallSystemFontSize, weight: .medium)
            label.textColor = .tertiaryLabelColor
            label.maximumNumberOfLines = 1
            label.lineBreakMode = .byTruncatingTail
            label.translatesAutoresizingMaskIntoConstraints = false
            containerView.addSubview(label)
            labelView = label
        }
        
        // The leftmost button that content trails against
        let contentTrailingAnchor: NSLayoutXAxisAnchor
        
        if let tagButton {
            contentTrailingAnchor = tagButton.leadingAnchor
            NSLayoutConstraint.activate([
                tagButton.trailingAnchor.constraint(equalTo: copyButton.leadingAnchor, constant: -buttonGap),
                tagButton.centerYAnchor.constraint(equalTo: containerView.centerYAnchor),
                tagButton.widthAnchor.constraint(equalToConstant: buttonSize),
                tagButton.heightAnchor.constraint(equalToConstant: buttonSize),
            ])
        } else {
            contentTrailingAnchor = copyButton.leadingAnchor
        }
        
        NSLayoutConstraint.activate([
            pinButton.trailingAnchor.constraint(equalTo: containerView.trailingAnchor, constant: -padding),
            pinButton.centerYAnchor.constraint(equalTo: containerView.centerYAnchor),
            pinButton.widthAnchor.constraint(equalToConstant: buttonSize),
            pinButton.heightAnchor.constraint(equalToConstant: buttonSize),
            
            copyButton.trailingAnchor.constraint(equalTo: pinButton.leadingAnchor, constant: -buttonGap),
            copyButton.centerYAnchor.constraint(equalTo: containerView.centerYAnchor),
            copyButton.widthAnchor.constraint(equalToConstant: buttonSize),
            copyButton.heightAnchor.constraint(equalToConstant: buttonSize),
            
            contentContainer.leadingAnchor.constraint(equalTo: containerView.leadingAnchor, constant: padding),
            contentContainer.trailingAnchor.constraint(equalTo: contentTrailingAnchor, constant: -10),
            contentContainer.topAnchor.constraint(equalTo: containerView.topAnchor, constant: verticalPadding),
        ])
        
        if let labelView {
            NSLayoutConstraint.activate([
                contentContainer.bottomAnchor.constraint(equalTo: labelView.topAnchor, constant: -2),
                labelView.leadingAnchor.constraint(equalTo: containerView.leadingAnchor, constant: padding),
                labelView.trailingAnchor.constraint(equalTo: copyButton.leadingAnchor, constant: -10),
                labelView.bottomAnchor.constraint(equalTo: containerView.bottomAnchor, constant: -verticalPadding),
            ])
        } else {
            contentContainer.bottomAnchor.constraint(equalTo: containerView.bottomAnchor, constant: -verticalPadding).isActive = true
        }
        
        
        // Accessibility: announce content type and text for VoiceOver
        containerView.setAccessibilityRole(.cell)
        let accessibilityLabel: String
        switch item {
        case .text(let text):
            accessibilityLabel = "Text: \(text.prefix(100))"
        case .url(let url, let metadata):
            accessibilityLabel = "Link: \(metadata?.title ?? url)"
        case .file(_, let metadata):
            accessibilityLabel = "File: \(metadata.fileName)"
        case .richText:
            accessibilityLabel = "Rich text"
        case .code(let code, _):
            accessibilityLabel = "Code: \(code.prefix(80))"
        case .image:
            accessibilityLabel = "Image"
        }
        containerView.setAccessibilityLabel(accessibilityLabel)
        if isPinned {
            containerView.setAccessibilityHelp("Pinned item. Double-click to copy.")
        } else {
            containerView.setAccessibilityHelp("Double-click to copy.")
        }
        
        return containerView
    }
    
    private func createPinButton(for item: ClipboardItem, isPinned: Bool, pinTag: Int, action: Selector) -> NSButton {
        let symbol = isPinned ? "pin.slash" : "pin"
        let desc = isPinned ? "Unpin" : "Pin"
        guard let image = NSImage(systemSymbolName: symbol, accessibilityDescription: desc) else {
            Logger.log("Failed to create pin button image", level: .error, category: Logger.ui)
            // Fallback to a simple button
            let button = NSButton(title: isPinned ? "Unpin" : "Pin", target: target, action: action)
            button.tag = pinTag
            return button
        }
        let button = NSButton(image: image, target: target, action: action)
        button.isBordered = false
        button.bezelStyle = .inline
        // Enhanced pin button styling - ensure same visual weight as copy button
        button.contentTintColor = .secondaryLabelColor
        button.translatesAutoresizingMaskIntoConstraints = false
        // Enable layer for smooth animations
        button.wantsLayer = true
        // Consistent sizing with copy button for visual harmony (28x28pt per Apple HIG)
        // Allow buttons to compress slightly if absolutely necessary (lower priority)
        let pinWidthConstraint = button.widthAnchor.constraint(equalToConstant: 28)
        pinWidthConstraint.priority = .defaultHigh // High priority but not required
        pinWidthConstraint.isActive = true
        button.heightAnchor.constraint(equalToConstant: 28).isActive = true
        button.setContentCompressionResistancePriority(.defaultHigh, for: .horizontal)
        button.tag = pinTag
        button.setAccessibilityLabel(isPinned ? "Unpin item" : "Pin item")
        
        let tracking = NSTrackingArea(
            rect: .zero,
            options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect],
            owner: target,
            userInfo: ["button": button]
        )
        button.addTrackingArea(tracking)
        return button
    }
    
    // MARK: - Content Type Specific Cell Creators
    
    private func createURLCell(urlString: String, metadata: URLMetadata?, in container: NSView, pinTag: Int) {
        let stackView = NSStackView()
        stackView.orientation = .vertical
        stackView.spacing = AppDesign.Spacing.xxs
        stackView.alignment = .leading
        stackView.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(stackView)
        
        // URL text — percent-decode for readability, blue color signals "link"
        let displayURL = urlString.removingPercentEncoding ?? urlString
        let urlField = TruncatedTextField(labelWithString: displayURL)
        urlField.font = .systemFont(ofSize: NSFont.systemFontSize + 0.5, weight: .medium)
        urlField.textColor = .systemBlue
        urlField.maximumNumberOfLines = 1
        urlField.toolTip = urlString
        stackView.addArrangedSubview(urlField)
        
        // Title or domain if available
        if let title = metadata?.title, !title.isEmpty {
            let titleField = TruncatedTextField(labelWithString: title)
            titleField.font = .systemFont(ofSize: NSFont.smallSystemFontSize + 1)
            titleField.textColor = .secondaryLabelColor
            titleField.maximumNumberOfLines = 1
            stackView.addArrangedSubview(titleField)
        } else if let domain = metadata?.domain {
            let domainField = TruncatedTextField(labelWithString: domain)
            domainField.font = .systemFont(ofSize: NSFont.smallSystemFontSize + 1)
            domainField.textColor = .secondaryLabelColor
            domainField.maximumNumberOfLines = 1
            stackView.addArrangedSubview(domainField)
        }
        
        NSLayoutConstraint.activate([
            stackView.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            stackView.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            stackView.topAnchor.constraint(equalTo: container.topAnchor),
            stackView.bottomAnchor.constraint(equalTo: container.bottomAnchor)
        ])
        
        // Add double-click gesture
        addDoubleClickGesture(to: stackView, pinTag: pinTag)
    }
    
    private func createFileCell(fileURL: URL, metadata: FileMetadata, in container: NSView, pinTag: Int) {
        let stackView = NSStackView()
        stackView.orientation = .vertical
        stackView.spacing = AppDesign.Spacing.xxs
        stackView.alignment = .leading
        stackView.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(stackView)
        
        // File name
        let fileNameField = TruncatedTextField(labelWithString: metadata.fileName)
        fileNameField.font = .systemFont(ofSize: NSFont.systemFontSize + 0.5, weight: .medium)
        fileNameField.textColor = .labelColor
        fileNameField.maximumNumberOfLines = 1
        stackView.addArrangedSubview(fileNameField)
        
        // Compact metadata line: containing folder • size • time
        var details: [String] = []
        
        let parentName = fileURL.deletingLastPathComponent().lastPathComponent
        if !parentName.isEmpty && parentName != "/" {
            details.append(parentName)
        }
        
        if let fileSize = metadata.fileSize {
            let formatter = ByteCountFormatter()
            formatter.countStyle = .file
            details.append(formatter.string(fromByteCount: fileSize))
        }
        if let modDate = metadata.modificationDate {
            let dateFormatter = DateFormatter()
            dateFormatter.dateStyle = .none
            dateFormatter.timeStyle = .short
            details.append(dateFormatter.string(from: modDate))
        }
        
        if !details.isEmpty {
            let detailField = TruncatedTextField(labelWithString: details.joined(separator: " · "))
            detailField.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
            detailField.textColor = .secondaryLabelColor
            detailField.maximumNumberOfLines = 1
            detailField.toolTip = fileURL.path
            stackView.addArrangedSubview(detailField)
        }
        
        NSLayoutConstraint.activate([
            stackView.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            stackView.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            stackView.topAnchor.constraint(equalTo: container.topAnchor),
            stackView.bottomAnchor.constraint(equalTo: container.bottomAnchor)
        ])
        
        // Add double-click gesture
        addDoubleClickGesture(to: stackView, pinTag: pinTag)
    }
    
    private func createRichTextCell(data: Data, in container: NSView, pinTag: Int) {
        // Extract plain text from rich text for consistent dark theme display
        // Rich text with formatting creates white backgrounds that clash with dark UI
        let textField: TruncatedTextField
        if let attributedString = try? NSKeyedUnarchiver.unarchivedObject(ofClass: NSAttributedString.self, from: data) {
            // Use plain text string from attributed string
            textField = TruncatedTextField(labelWithString: attributedString.string)
        } else {
            // Fallback
            textField = TruncatedTextField(labelWithString: "")
        }
        
        // Style as regular text to match the dark theme
        textField.font = .systemFont(ofSize: NSFont.systemFontSize + 0.5, weight: .regular)
        textField.textColor = .labelColor
        textField.backgroundColor = .clear
        textField.isBordered = false
        textField.isSelectable = false
        textField.isEditable = false
        textField.translatesAutoresizingMaskIntoConstraints = false
        textField.maximumNumberOfLines = 3
        textField.lineBreakMode = .byTruncatingTail
        textField.alignment = .left
        container.addSubview(textField)
        NSLayoutConstraint.activate([
            textField.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            textField.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            textField.topAnchor.constraint(equalTo: container.topAnchor),
            textField.bottomAnchor.constraint(equalTo: container.bottomAnchor)
        ])
        
        // Add double-click gesture
        addDoubleClickGesture(to: textField, pinTag: pinTag)
    }
    
    private func createCodeCell(code: String, language: String?, in container: NSView, pinTag: Int) {
        let stackView = NSStackView()
        stackView.orientation = .vertical
        stackView.spacing = AppDesign.Spacing.xxs
        stackView.alignment = .leading
        stackView.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(stackView)
        
        let codeLabel = NSTextField(labelWithString: "Code")
        codeLabel.font = .systemFont(ofSize: NSFont.smallSystemFontSize, weight: .semibold)
        codeLabel.textColor = .tertiaryLabelColor
        stackView.addArrangedSubview(codeLabel)
        
        // Code preview (truncated, monospace)
        let codeField = TruncatedTextField(labelWithString: code)
        codeField.font = .monospacedSystemFont(ofSize: NSFont.smallSystemFontSize, weight: .regular)
        codeField.textColor = .labelColor
        codeField.backgroundColor = .clear
        codeField.maximumNumberOfLines = 2
        codeField.lineBreakMode = .byTruncatingTail
        stackView.addArrangedSubview(codeField)
        
        NSLayoutConstraint.activate([
            stackView.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            stackView.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            stackView.topAnchor.constraint(equalTo: container.topAnchor),
            stackView.bottomAnchor.constraint(equalTo: container.bottomAnchor)
        ])
        
        // Add double-click gesture
        addDoubleClickGesture(to: stackView, pinTag: pinTag)
    }
    
    // MARK: - Double-Click Gesture Helper
    
    private func addDoubleClickGesture(to view: NSView, pinTag: Int) {
        let doubleClick = NSClickGestureRecognizer(target: target, action: #selector(ClipboardWindowController.handleCellDoubleClick(_:)))
        doubleClick.numberOfClicksRequired = 2
        doubleClick.delaysPrimaryMouseButtonEvents = false
        view.addGestureRecognizer(doubleClick)
        objc_setAssociatedObject(view, "pinTag", NSNumber(value: pinTag), .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
    }
}


