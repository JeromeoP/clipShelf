import Cocoa
import UniformTypeIdentifiers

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
        
        container.addSubview(header)
        // Enhanced padding for section headers
        NSLayoutConstraint.activate([
            header.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 14),
            header.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -14),
            header.topAnchor.constraint(equalTo: container.topAnchor, constant: 10),
            header.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -10)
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
        stackView.spacing = 16 // Enhanced spacing for better visual hierarchy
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
        onPin: Selector
    ) -> NSView {
        // Main container view
        let containerView = NSView()
        containerView.wantsLayer = true
        
        // Enhanced corner radius for modern Apple design (8pt for better visual appeal)
        containerView.layer?.cornerRadius = 8
        containerView.layer?.masksToBounds = false
        
        // Subtle shadow for depth (only when not selected)
        containerView.shadow = NSShadow()
        containerView.shadow?.shadowBlurRadius = 4
        containerView.shadow?.shadowColor = NSColor.black.withAlphaComponent(0.06)
        containerView.shadow?.shadowOffset = NSSize(width: 0, height: 1)
        
        // Layout row: content + spacer + actions
        let row = NSStackView()
        row.orientation = .horizontal
        row.spacing = 10 // Reduced to fit constraints better
        row.alignment = .centerY
        row.translatesAutoresizingMaskIntoConstraints = false
        row.distribution = .fill
        containerView.addSubview(row)

        // Fixed content width for consistent text/image sizing
        // Calculation: 300pt column - 28pt padding (14 each) - 10pt spacing - 62pt buttons (28+6+28) = 200pt
        // Using 198pt to ensure all constraints fit comfortably with some margin
        let contentWidth: CGFloat = 198

        // Content container (text or image)
        let contentContainer = NSView()
        contentContainer.translatesAutoresizingMaskIntoConstraints = false
        row.addArrangedSubview(contentContainer)
        // Set content width - use >= constraint to allow flexibility
        contentContainer.widthAnchor.constraint(greaterThanOrEqualToConstant: contentWidth).isActive = true
        // Set preferred width with high priority (but not required)
        let preferredWidthConstraint = contentContainer.widthAnchor.constraint(equalToConstant: contentWidth)
        preferredWidthConstraint.priority = .defaultHigh
        preferredWidthConstraint.isActive = true
        // Content should grow to fill available space but respect minimum
        contentContainer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        contentContainer.setContentCompressionResistancePriority(.defaultHigh, for: .horizontal)

        switch item {
        case .text(let text):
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
            contentContainer.addSubview(textField)
            NSLayoutConstraint.activate([
                textField.leadingAnchor.constraint(equalTo: contentContainer.leadingAnchor),
                textField.trailingAnchor.constraint(equalTo: contentContainer.trailingAnchor),
                textField.topAnchor.constraint(equalTo: contentContainer.topAnchor),
                textField.bottomAnchor.constraint(equalTo: contentContainer.bottomAnchor)
            ])
            
        case .url(let urlString, let metadata):
            createURLCell(urlString: urlString, metadata: metadata, in: contentContainer)
            
        case .file(let fileURL, let metadata):
            createFileCell(fileURL: fileURL, metadata: metadata, in: contentContainer)
            
        case .richText(let data):
            createRichTextCell(data: data, in: contentContainer)
            
        case .code(let code, let metadata):
            createCodeCell(code: code, language: metadata?.language, in: contentContainer)
            
        case .image(let imageData):
            if let image = NSImage(data: imageData) {
                let imageView = NSImageView(image: image)
                imageView.imageScaling = .scaleProportionallyDown
                imageView.translatesAutoresizingMaskIntoConstraints = false
                contentContainer.addSubview(imageView)
                NSLayoutConstraint.activate([
                    imageView.leadingAnchor.constraint(equalTo: contentContainer.leadingAnchor),
                    imageView.trailingAnchor.constraint(equalTo: contentContainer.trailingAnchor),
                    imageView.topAnchor.constraint(equalTo: contentContainer.topAnchor),
                    imageView.bottomAnchor.constraint(equalTo: contentContainer.bottomAnchor),
                    imageView.heightAnchor.constraint(lessThanOrEqualToConstant: 150)
                ])
            }
        }

        // Actions stack
        let actions = NSStackView()
        actions.orientation = .horizontal
        actions.spacing = 6 // Optimal spacing between buttons
        actions.alignment = .centerY
        actions.translatesAutoresizingMaskIntoConstraints = false
        // Actions stack should maintain size but can compress if absolutely necessary
        actions.setContentHuggingPriority(.required, for: .horizontal)
        actions.setContentCompressionResistancePriority(.defaultHigh, for: .horizontal)
        
        // Copy button
        guard let copyImage = NSImage(systemSymbolName: "doc.on.clipboard", accessibilityDescription: "Copy") else {
            Logger.log("Failed to create copy button image", level: .error, category: Logger.ui)
            // Fallback button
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
        // Enhanced button styling with better visual feedback
        copyButton.contentTintColor = .secondaryLabelColor
        // Enable layer for smooth animations
        copyButton.wantsLayer = true
        // Standard button size - optimal touch target (28pt per Apple HIG)
        // Allow buttons to compress slightly if absolutely necessary (lower priority)
        let copyWidthConstraint = copyButton.widthAnchor.constraint(equalToConstant: 28)
        copyWidthConstraint.priority = .defaultHigh // High priority but not required
        copyWidthConstraint.isActive = true
        copyButton.heightAnchor.constraint(equalToConstant: 28).isActive = true
        copyButton.setContentCompressionResistancePriority(.defaultHigh, for: .horizontal)
        actions.addArrangedSubview(copyButton)
        
        // Hover tracking for pointer cursor
        let copyTracking = NSTrackingArea(
            rect: .zero,
            options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect],
            owner: target,
            userInfo: ["button": copyButton]
        )
        copyButton.addTrackingArea(copyTracking)

        // Pin/unpin button
        let pinButton = createPinButton(for: item, isPinned: isPinned, pinTag: pinTag, action: onPin)
        actions.addArrangedSubview(pinButton)

        row.addArrangedSubview(actions)

        // Enhanced padding for better visual breathing room
        NSLayoutConstraint.activate([
            row.leadingAnchor.constraint(equalTo: containerView.leadingAnchor, constant: 14),
            row.trailingAnchor.constraint(equalTo: containerView.trailingAnchor, constant: -14),
            row.topAnchor.constraint(equalTo: containerView.topAnchor, constant: 10),
            row.bottomAnchor.constraint(equalTo: containerView.bottomAnchor, constant: -10),
        ])
        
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
        
        // Hover tracking for pointer cursor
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
    
    private func createURLCell(urlString: String, metadata: URLMetadata?, in container: NSView) {
        let stackView = NSStackView()
        stackView.orientation = .vertical
        stackView.spacing = 4
        stackView.alignment = .leading
        stackView.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(stackView)
        
        // URL row with icon
        let urlRow = NSStackView()
        urlRow.orientation = .horizontal
        urlRow.spacing = 6
        urlRow.alignment = .centerY
        
        // Link icon
        if let linkIcon = NSImage(systemSymbolName: "link", accessibilityDescription: "URL") {
            let iconView = NSImageView(image: linkIcon)
            iconView.contentTintColor = .systemBlue
            iconView.imageScaling = .scaleProportionallyUpOrDown
            iconView.translatesAutoresizingMaskIntoConstraints = false
            iconView.widthAnchor.constraint(equalToConstant: 14).isActive = true
            iconView.heightAnchor.constraint(equalToConstant: 14).isActive = true
            urlRow.addArrangedSubview(iconView)
        }
        
        // URL text
        let urlField = TruncatedTextField(labelWithString: urlString)
        urlField.font = .systemFont(ofSize: NSFont.systemFontSize + 0.5, weight: .medium)
        urlField.textColor = .systemBlue
        urlField.maximumNumberOfLines = 1
        urlRow.addArrangedSubview(urlField)
        
        stackView.addArrangedSubview(urlRow)
        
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
    }
    
    private func createFileCell(fileURL: URL, metadata: FileMetadata, in container: NSView) {
        let stackView = NSStackView()
        stackView.orientation = .vertical
        stackView.spacing = 4
        stackView.alignment = .leading
        stackView.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(stackView)
        
        // File row with icon
        let fileRow = NSStackView()
        fileRow.orientation = .horizontal
        fileRow.spacing = 6
        fileRow.alignment = .centerY
        
        // File icon (use system icon for file type)
        let fileIcon: NSImage
        if #available(macOS 12.0, *), let fileType = metadata.fileType, let contentType = UTType(filenameExtension: fileType) {
            fileIcon = NSWorkspace.shared.icon(for: contentType)
        } else if #available(macOS 12.0, *) {
            // Fallback: use generic document icon if we can't determine content type
            fileIcon = NSWorkspace.shared.icon(for: .data)
        } else {
            // Pre-macOS 12 fallback
            fileIcon = NSWorkspace.shared.icon(forFileType: metadata.fileType ?? "")
        }
        let iconView = NSImageView(image: fileIcon)
        iconView.imageScaling = .scaleProportionallyUpOrDown
        iconView.translatesAutoresizingMaskIntoConstraints = false
        iconView.widthAnchor.constraint(equalToConstant: 16).isActive = true
        iconView.heightAnchor.constraint(equalToConstant: 16).isActive = true
        fileRow.addArrangedSubview(iconView)
        
        // File name
        let fileNameField = TruncatedTextField(labelWithString: metadata.fileName)
        fileNameField.font = .systemFont(ofSize: NSFont.systemFontSize + 0.5, weight: .medium)
        fileNameField.textColor = .labelColor
        fileNameField.maximumNumberOfLines = 1
        fileRow.addArrangedSubview(fileNameField)
        
        stackView.addArrangedSubview(fileRow)
        
        // File path and metadata
        let pathRow = NSStackView()
        pathRow.orientation = .horizontal
        pathRow.spacing = 8
        pathRow.alignment = .centerY
        
        // Path
        let pathField = TruncatedTextField(labelWithString: fileURL.path)
        pathField.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        pathField.textColor = .secondaryLabelColor
        pathField.maximumNumberOfLines = 1
        pathRow.addArrangedSubview(pathField)
        
        // File size and date if available
        var metadataString = ""
        if let fileSize = metadata.fileSize {
            let formatter = ByteCountFormatter()
            formatter.countStyle = .file
            metadataString += formatter.string(fromByteCount: fileSize)
        }
        if let modDate = metadata.modificationDate {
            let dateFormatter = DateFormatter()
            dateFormatter.dateStyle = .none
            dateFormatter.timeStyle = .short
            if !metadataString.isEmpty {
                metadataString += " • "
            }
            metadataString += dateFormatter.string(from: modDate)
        }
        
        if !metadataString.isEmpty {
            let metadataField = TruncatedTextField(labelWithString: metadataString)
            metadataField.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
            metadataField.textColor = .tertiaryLabelColor
            pathRow.addArrangedSubview(metadataField)
        }
        
        stackView.addArrangedSubview(pathRow)
        
        NSLayoutConstraint.activate([
            stackView.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            stackView.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            stackView.topAnchor.constraint(equalTo: container.topAnchor),
            stackView.bottomAnchor.constraint(equalTo: container.bottomAnchor)
        ])
    }
    
    private func createRichTextCell(data: Data, in container: NSView) {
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
    }
    
    private func createCodeCell(code: String, language: String?, in container: NSView) {
        let stackView = NSStackView()
        stackView.orientation = .vertical
        stackView.spacing = 4
        stackView.alignment = .leading
        stackView.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(stackView)
        
        // Code icon and label row
        let headerRow = NSStackView()
        headerRow.orientation = .horizontal
        headerRow.spacing = 6
        headerRow.alignment = .centerY
        
        // Code icon
        if let codeIcon = NSImage(systemSymbolName: "curlybraces", accessibilityDescription: "Code") {
            let iconView = NSImageView(image: codeIcon)
            iconView.contentTintColor = .secondaryLabelColor
            iconView.imageScaling = .scaleProportionallyUpOrDown
            iconView.translatesAutoresizingMaskIntoConstraints = false
            iconView.widthAnchor.constraint(equalToConstant: 14).isActive = true
            iconView.heightAnchor.constraint(equalToConstant: 14).isActive = true
            headerRow.addArrangedSubview(iconView)
        }
        
        // "Code" label
        let codeLabel = NSTextField(labelWithString: "Code")
        codeLabel.font = .systemFont(ofSize: NSFont.smallSystemFontSize, weight: .semibold)
        codeLabel.textColor = .secondaryLabelColor
        headerRow.addArrangedSubview(codeLabel)
        
        stackView.addArrangedSubview(headerRow)
        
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
    }
}


