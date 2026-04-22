import Cocoa

extension ClipboardWindowController {

    // MARK: - Key Event Handling

    func handleKeyDown(_ event: NSEvent) -> NSEvent? {
        guard window?.isKeyWindow == true else { return event }
        
        if labelPopover?.isShown == true {
            return event
        }
        
        let key = event.keyCode
        let flags = event.modifierFlags
        let isSearchFieldFocused = searchField?.currentEditor() != nil
        
        if key == KeyboardKey.f && flags.contains(.command) {
            clearSelection()
            searchField?.becomeFirstResponder()
            return nil
        }
        
        if key == KeyboardKey.escape {
            if let searchField = self.searchField, !searchField.stringValue.isEmpty {
                searchField.stringValue = ""
                performSearch("")
                window?.makeFirstResponder(window?.contentView)
                return nil
            }
            self.window?.close()
            return nil
        }
        
        if !isSearchFieldFocused && selectedIndex >= 0 && selectedIndex < rows.count {
            if matchesShortcut(UserDefaults.standard.pinShortcut, key: key, flags: flags) {
                if case .item(let item, let isPinned, _) = rows[selectedIndex], !isPinned {
                    clipboardManager.togglePin(item) { [weak self] in
                        guard let self = self else { return }
                        self.rebuildDataSource()
                        self.tableView?.reloadData()
                    }
                    return nil
                }
            }
            
            if matchesShortcut(UserDefaults.standard.unpinShortcut, key: key, flags: flags) {
                if case .item(let item, let isPinned, _) = rows[selectedIndex], isPinned {
                    clipboardManager.togglePin(item) { [weak self] in
                        guard let self = self else { return }
                        self.rebuildDataSource()
                        self.tableView?.reloadData()
                    }
                    return nil
                }
            }
            
            if matchesShortcut(UserDefaults.standard.editShortcut, key: key, flags: flags) {
                let indexToEdit = selectedIndex
                Task { @MainActor [weak self] in
                    self?.editItemAtIndex(indexToEdit)
                }
                return nil
            }
        }
        
        if isSearchFieldFocused {
        switch key {
            case KeyboardKey.downArrow:
                window?.makeFirstResponder(window?.contentView)
                selectedIndex = -1
                selectFirstItem()
                return nil
            case KeyboardKey.upArrow:
                window?.makeFirstResponder(window?.contentView)
                selectLastItem()
                return nil
            default:
                return event
            }
        }
        
        switch key {
        case KeyboardKey.downArrow:
            selectNext()
            return nil
        case KeyboardKey.upArrow:
            selectPrevious()
            return nil
        case KeyboardKey.leftArrow:
            Task { @MainActor in self.switchToPreviousCollection() }
            return nil
        case KeyboardKey.rightArrow:
            Task { @MainActor in self.switchToNextCollection() }
            return nil
        case KeyboardKey.space:
            if selectedIndex >= 0 && selectedIndex < rows.count {
                copyItemAtIndex(selectedIndex)
                NotificationCenter.default.post(name: .onboardingDidCopyWithKeyboard, object: nil)
            }
            return nil
        case KeyboardKey.delete:
            if selectedIndex >= 0 && selectedIndex < rows.count {
                deleteItemAtIndex(selectedIndex, animated: true)
            }
            return nil
        case KeyboardKey.l:
            if selectedIndex >= 0 && selectedIndex < rows.count,
               case .item(_, let isPinned, _) = rows[selectedIndex], isPinned {
                let indexToEdit = selectedIndex
                Task { @MainActor [weak self] in
                    self?.editPinLabel(at: indexToEdit)
                }
            }
            return nil
        case KeyboardKey.o:
            if selectedIndex >= 0 && selectedIndex < rows.count {
                previewImageIfSelected(at: selectedIndex)
            }
            return nil
        default:
            return event
        }
    }

    // MARK: - Shortcut Matching

    private func matchesShortcut(_ shortcut: String, key: UInt16, flags: NSEvent.ModifierFlags) -> Bool {
        let shortcutTrimmed = shortcut.trimmingCharacters(in: .whitespaces)
        let shortcutLower = shortcutTrimmed.lowercased()
        
        let isSingleKey = !shortcutLower.contains("⌘") && !shortcutLower.contains("⇧") && !shortcutLower.contains("⌥") && 
                         !shortcutLower.contains("⌃") && !shortcutLower.contains("cmd") && !shortcutLower.contains("shift") && 
                         !shortcutLower.contains("option") && !shortcutLower.contains("alt") && 
                         !shortcutLower.contains("control") && !shortcutLower.contains("ctrl")
        
        if isSingleKey {
            if flags.contains(.command) || flags.contains(.shift) || flags.contains(.option) || flags.contains(.control) {
                return false
            }
            
            if shortcutLower == "p" {
                return key == KeyboardKey.p
            } else if shortcutLower == "u" {
                return key == KeyboardKey.u
            } else if shortcutLower == "e" {
                return key == KeyboardKey.e
            }
            return false
        }
        
        let requiresCommand = shortcutLower.contains("⌘") || shortcutLower.contains("cmd")
        let requiresShift = shortcutLower.contains("⇧") || shortcutLower.contains("shift")
        let requiresOption = shortcutLower.contains("⌥") || shortcutLower.contains("option") || shortcutLower.contains("alt")
        let requiresControl = shortcutLower.contains("⌃") || shortcutLower.contains("control") || shortcutLower.contains("ctrl")
        
        let hasCommand = flags.contains(.command)
        let hasShift = flags.contains(.shift)
        let hasOption = flags.contains(.option)
        let hasControl = flags.contains(.control)
        
        if requiresCommand != hasCommand { return false }
        if requiresShift != hasShift { return false }
        if requiresOption != hasOption { return false }
        if requiresControl != hasControl { return false }
        
        var expectedKey: UInt16? = nil
        
        if shortcutLower.contains(" p") || shortcutLower.hasSuffix("p") {
            expectedKey = KeyboardKey.p
        } else if shortcutLower.contains(" u") || shortcutLower.hasSuffix("u") {
            expectedKey = KeyboardKey.u
        } else if shortcutLower.contains(" e") || shortcutLower.hasSuffix("e") {
            expectedKey = KeyboardKey.e
        } else if shortcutLower.contains(" v") || shortcutLower.hasSuffix("v") {
            expectedKey = 9 // V key
        } else if shortcutLower.contains(" f") || shortcutLower.hasSuffix("f") {
            expectedKey = KeyboardKey.f
        } else if shortcutLower.contains(" c") || shortcutLower.hasSuffix("c") {
            expectedKey = 8 // C key
        }
        
        if let expected = expectedKey {
            return key == expected
        }
        
        return false
    }

    // MARK: - Navigation

    private func selectLastItem() {
        var lastItemIndex = -1
        for (index, row) in rows.enumerated().reversed() {
            if case .item = row {
                lastItemIndex = index
                break
            }
        }
        if lastItemIndex >= 0 {
            setSelection(lastItemIndex)
            playNavigationFeedback()
        }
    }

    private func selectNext() {
        guard !rows.isEmpty else { return }
        
        var nextIndex = selectedIndex + 1
        while nextIndex < rows.count {
            if case .item = rows[nextIndex] {
                setSelection(nextIndex)
            playNavigationFeedback()
                
                checkAndLoadMoreIfNeeded(currentIndex: nextIndex)
                return
            }
            nextIndex += 1
        }
        
        if searchQuery.isEmpty && displayedUnpinnedCount < totalUnpinnedCount && !isLoadingMore {
            loadMoreItems()
        }
    }

    private func checkAndLoadMoreIfNeeded(currentIndex: Int) {
        guard searchQuery.isEmpty else { return }
        let itemsFromEnd = rows.count - currentIndex
        if itemsFromEnd <= 5 && displayedUnpinnedCount < totalUnpinnedCount && !isLoadingMore {
            loadMoreItems()
        }
    }

    private func selectPrevious() {
        guard !rows.isEmpty else { return }
        
        if selectedIndex == -1 {
            var firstItemIndex = 0
            while firstItemIndex < rows.count {
                if case .item = rows[firstItemIndex] {
                    setSelection(firstItemIndex)
            playNavigationFeedback()
                    return
                }
                firstItemIndex += 1
            }
        } else if selectedIndex > 0 {
            var prevIndex = selectedIndex - 1
            while prevIndex >= 0 {
                if case .item = rows[prevIndex] {
                    setSelection(prevIndex)
            playNavigationFeedback()
                    return
        }
                prevIndex -= 1
            }
        }
    }

    private func playNavigationFeedback() {
        let isDisabled = UserDefaults.standard.disableHapticFeedback
        
        if !isDisabled {
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .default)
        }
    }

    // MARK: - Copy Item via Keyboard

    private func copyItemAtIndex(_ index: Int) {
        guard index >= 0 && index < rows.count else { return }
        guard case .item(let item, _, _) = rows[index] else { return }
        
        shouldSelectFirstAfterRefresh = true
        
        clipboardManager.ignoreNextPasteboardChange(moveToTop: item)
        
        NSPasteboard.general.clearContents()
        switch item {
        case .text(let text):
            NSPasteboard.general.setString(text, forType: .string)
        case .image(let imageData):
            NSPasteboard.general.setData(imageData, forType: .tiff)
        case .url(let urlString, _):
            NSPasteboard.general.setString(urlString, forType: .string)
        case .file(let fileURL, _):
            NSPasteboard.general.clearContents()
            let success = NSPasteboard.general.writeObjects([fileURL as NSPasteboardWriting])
            if success {
                NSPasteboard.general.setString(fileURL.path, forType: .string)
            } else {
                Logger.log("Failed to write file URL to pasteboard, falling back to path string", level: .warning, category: Logger.clipboard)
                NSPasteboard.general.setString(fileURL.path, forType: .string)
            }
        case .richText(let data):
            if let attributedString = try? NSKeyedUnarchiver.unarchivedObject(ofClass: NSAttributedString.self, from: data) {
                if let rtfData = attributedString.rtf(from: NSRange(location: 0, length: attributedString.length), documentAttributes: [:]) {
                    NSPasteboard.general.setData(rtfData, forType: .rtf)
                }
                NSPasteboard.general.setString(attributedString.string, forType: .string)
            }
        case .code(let code, _):
            NSPasteboard.general.setString(code, forType: .string)
        }
        
        if !UserDefaults.standard.disableHapticFeedback {
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .default)
        }
        Logger.log("Item copied via keyboard", category: Logger.clipboard)
        NotificationCenter.default.post(name: .clipboardItemCopiedFromClipShelf, object: nil)
        
        let itemTag = pinTag(for: item)
        if let tableView = self.tableView,
           let rowView = tableView.rowView(atRow: index, makeIfNecessary: false),
           let copyButton = findCopyButton(in: rowView, withTag: itemTag),
           let originalImage = copyButton.image {
            copyButton.wantsLayer = true
            
            copyButton.image = NSImage(systemSymbolName: "checkmark.circle.fill", accessibilityDescription: "Copied")
            
            NSAnimationContext.runAnimationGroup({ context in
                context.duration = 0.2
                context.timingFunction = CAMediaTimingFunction(controlPoints: 0.25, 0.1, 0.25, 1.0)
                context.allowsImplicitAnimation = true
                copyButton.contentTintColor = .systemGreen
                copyButton.layer?.transform = CATransform3DMakeScale(1.05, 1.05, 1.0)
            }, completionHandler: {
                NSAnimationContext.runAnimationGroup({ context in
                    context.duration = 0.15
                    context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                    context.allowsImplicitAnimation = true
                    copyButton.layer?.transform = CATransform3DIdentity
                })
            })
            
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(0.6))
                await NSAnimationContext.runAnimationGroup({ context in
                    context.duration = 0.2
                    context.timingFunction = CAMediaTimingFunction(controlPoints: 0.25, 0.1, 0.25, 1.0)
                    context.allowsImplicitAnimation = true
                    copyButton.image = originalImage
                    copyButton.contentTintColor = .secondaryLabelColor
                })
            }
        }
        
        if UserDefaults.standard.closeAppOnCopy {
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(0.15))
                self.window?.close()
            }
        }
    }

    private func findCopyButton(in view: NSView, withTag tag: Int) -> NSButton? {
        for subview in view.subviews {
            if let button = subview as? NSButton,
               button.tag == tag,
               button.action == #selector(copyItem(_:)) {
                return button
            }
            if let found = findCopyButton(in: subview, withTag: tag) {
                return found
            }
        }
        return nil
    }

    // MARK: - Delete Item

    func deleteItemAtIndex(_ index: Int, animated: Bool = true) {
        guard index >= 0 && index < rows.count else { return }
        guard case .item(let item, _, _) = rows[index] else { return }
        guard let tableView = self.tableView else { return }
        
        guard let rowView = tableView.rowView(atRow: index, makeIfNecessary: false),
              let cellView = rowView.subviews.first else {
            clipboardManager.deleteItem(item) { [weak self] in
                guard let self = self else { return }
                self.rebuildDataSource()
                tableView.reloadData()
                self.adjustSelectionAfterDeletion(at: index)
            }
            return
        }
        
        if animated {
            let originalFrame = cellView.frame
            
            cellView.wantsLayer = true
            
            NSAnimationContext.runAnimationGroup({ context in
                context.duration = 0.3
                context.allowsImplicitAnimation = true
                context.timingFunction = CAMediaTimingFunction(controlPoints: 0.25, 0.1, 0.25, 1.0)
                
                cellView.layer?.opacity = 0.0
                
                cellView.layer?.transform = CATransform3DMakeTranslation(originalFrame.width + 50, 0, 0)
                
                rowView.alphaValue = 0
                
            }, completionHandler: { [weak self] in
                guard let self = self else { return }
                
                cellView.layer?.opacity = 1.0
                cellView.layer?.transform = CATransform3DIdentity
                rowView.alphaValue = 1.0
                
                Task { @MainActor [weak self] in
                    guard let self = self else { return }
                    self.clipboardManager.deleteItem(item) { [weak self] in
                        guard let self = self else { return }
                        self.rebuildDataSource()
                        tableView.reloadData()
                        self.adjustSelectionAfterDeletion(at: index)
                    }
                }
            })
        } else {
            clipboardManager.deleteItem(item) { [weak self] in
                guard let self = self else { return }
                self.rebuildDataSource()
                tableView.reloadData()
                self.adjustSelectionAfterDeletion(at: index)
            }
        }
    }

    private func adjustSelectionAfterDeletion(at deletedIndex: Int) {
        if deletedIndex < rows.count {
            Task { @MainActor [weak self] in
                self?.setSelection(deletedIndex)
            }
        } else if !rows.isEmpty {
            Task { @MainActor [weak self] in
                guard let self = self else { return }
                let newIndex = self.rows.count - 1
                if newIndex >= 0 {
                    self.setSelection(newIndex)
                } else {
                    self.selectedIndex = -1
                    self.tableView?.deselectAll(nil)
                }
            }
        } else {
            selectedIndex = -1
            tableView?.deselectAll(nil)
        }
    }

    // MARK: - Edit Item

    func editItemAtIndex(_ index: Int) {
        guard index >= 0 && index < rows.count else { return }
        guard case .item(let item, _, _) = rows[index] else { return }
        guard let window = self.window, window.isVisible else {
            Logger.log("Window not available or not visible, cannot edit", level: .error, category: Logger.ui)
            return
        }
        
        Logger.log("Opening edit dialog for item at index \(index)", category: Logger.ui)
        
        isShowingEditSheet = true
        Logger.log("Set isShowingEditSheet = true", category: Logger.ui)
        
        NotificationCenter.default.removeObserver(self, name: NSApplication.didResignActiveNotification, object: nil)
        Logger.log("Removed focus loss observer", category: Logger.ui)
        
        var editableText: String?
        var itemType: String = ""
        
        switch item {
        case .text(let text):
            editableText = text
            itemType = "Text"
        case .richText(let data):
            if let attributedString = try? NSAttributedString(data: data, options: [.documentType: NSAttributedString.DocumentType.rtf], documentAttributes: nil) {
                editableText = attributedString.string
                itemType = "Rich Text"
            }
        case .code(let code, let metadata):
            editableText = code
            itemType = "Code (\(metadata?.language ?? "plain"))"
        case .url(let urlString, _):
            editableText = urlString
            itemType = "URL"
        case .image:
            isShowingEditSheet = false
            showEditErrorAlert(message: "Images cannot be edited")
            return
        case .file:
            isShowingEditSheet = false
            showEditErrorAlert(message: "File references cannot be edited")
            return
        }
        
        guard let text = editableText else {
            isShowingEditSheet = false
            showEditErrorAlert(message: "This item cannot be edited")
            return
        }
        
        let sheet = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 500, height: 300),
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered,
            defer: false
        )
        sheet.title = "Edit \(itemType)"
        sheet.isFloatingPanel = true
        sheet.level = .modalPanel
        
        let contentView = NSView(frame: sheet.contentView!.bounds)
        contentView.wantsLayer = true
        
        let scrollView = NSScrollView(frame: NSRect(x: 20, y: 60, width: 460, height: 200))
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.borderType = .bezelBorder
        scrollView.autoresizingMask = [.width, .height]
        
        let textView = NSTextView(frame: scrollView.bounds)
        textView.string = text
        textView.isEditable = true
        textView.isSelectable = true
        textView.font = .systemFont(ofSize: 13)
        textView.textColor = .labelColor
        textView.backgroundColor = .textBackgroundColor
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.autoresizingMask = [.width]
        textView.textContainer?.widthTracksTextView = true
        textView.textContainer?.containerSize = NSSize(width: scrollView.contentSize.width, height: .greatestFiniteMagnitude)
        
        scrollView.documentView = textView
        contentView.addSubview(scrollView)
        
        let cancelButton = NSButton(frame: NSRect(x: 20, y: 20, width: 100, height: 28))
        cancelButton.title = "Cancel"
        cancelButton.bezelStyle = .rounded
        cancelButton.keyEquivalent = "\u{1b}"
        cancelButton.target = self
        cancelButton.action = #selector(cancelEdit(_:))
        contentView.addSubview(cancelButton)
        
        let saveButton = NSButton(frame: NSRect(x: 380, y: 20, width: 100, height: 28))
        saveButton.title = "Save"
        saveButton.bezelStyle = .rounded
        saveButton.keyEquivalent = "\r"
        saveButton.target = self
        saveButton.action = #selector(saveEdit(_:))
        contentView.addSubview(saveButton)
        
        sheet.contentView = contentView
        
        self.editSheetData = (item: item, index: index, textView: textView)
        self.currentEditSheet = sheet
        
        Logger.log("Stored edit data - item type: \(itemType), index: \(index)", category: Logger.ui)
        
        guard window.isVisible else {
            Logger.log("Window is no longer visible after setup, cannot show edit sheet", level: .error, category: Logger.ui)
            isShowingEditSheet = false
            editSheetData = nil
            currentEditSheet = nil
            NotificationCenter.default.addObserver(
                self,
                selector: #selector(closeOnFocusLoss),
                name: NSApplication.didResignActiveNotification,
                object: nil
            )
            Logger.log("Re-added observer after aborting edit", category: Logger.ui)
            return
        }
        
        Logger.log("Presenting edit sheet on window: \(window)", category: Logger.ui)
        window.beginSheet(sheet) { [weak self] response in
            Logger.log("Edit sheet closed", category: Logger.ui)
            self?.isShowingEditSheet = false
            self?.editSheetData = nil
            self?.currentEditSheet = nil
            
            guard let self = self else { return }
            NotificationCenter.default.addObserver(
                self,
                selector: #selector(closeOnFocusLoss),
                name: NSApplication.didResignActiveNotification,
                object: nil
            )
            Logger.log("Re-added focus loss observer after editing", category: Logger.ui)
        }
        
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(0.15))
            guard let sheet = self?.currentEditSheet,
                  let textView = self?.editSheetData?.textView,
                  sheet.isVisible else { return }
            
            sheet.makeFirstResponder(textView)
            textView.selectAll(nil)
            Logger.log("Text view focused and selected", category: Logger.ui)
        }
    }

    @objc private func cancelEdit(_ sender: NSButton) {
        Logger.log("Edit cancelled", category: Logger.ui)
        
        guard let sheet = currentEditSheet,
              let parentWindow = sheet.sheetParent else {
            Logger.log("Could not find sheet or parent window", level: .error, category: Logger.ui)
            return
        }
        
        isShowingEditSheet = false
        editSheetData = nil
        currentEditSheet = nil
        
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(closeOnFocusLoss),
            name: NSApplication.didResignActiveNotification,
            object: nil
        )
        Logger.log("Re-added focus loss observer after manual cancel", category: Logger.ui)
        
        parentWindow.endSheet(sheet)
    }

    @objc private func saveEdit(_ sender: NSButton) {
        Logger.log("Save edit button clicked", category: Logger.ui)
        
        guard let sheet = currentEditSheet else {
            Logger.log("Could not find current edit sheet", level: .error, category: Logger.ui)
            return
        }
        
        guard let parentWindow = sheet.sheetParent else {
            Logger.log("Could not find parent window", level: .error, category: Logger.ui)
            return
        }
        
        guard let editData = editSheetData else {
            Logger.log("Could not retrieve edit data", level: .error, category: Logger.ui)
            return
        }
        
        let newText = editData.textView.string
        Logger.log("Saving edited item with text: \(newText.prefix(50))...", category: Logger.ui)
        
        isShowingEditSheet = false
        let originalItem = editData.item
        let index = editData.index
        editSheetData = nil
        currentEditSheet = nil
        
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(closeOnFocusLoss),
            name: NSApplication.didResignActiveNotification,
            object: nil
        )
        Logger.log("Re-added focus loss observer after save", category: Logger.ui)
        
        parentWindow.endSheet(sheet)
        
        saveEditedItem(originalItem: originalItem, newText: newText, at: index)
    }

    private func showEditErrorAlert(message: String) {
        let alert = NSAlert()
        alert.messageText = "Cannot Edit"
        alert.informativeText = message
        alert.alertStyle = .informational
        alert.addButton(withTitle: "OK")
        
        isShowingAlert = true
        
        NotificationCenter.default.removeObserver(self, name: NSApplication.didResignActiveNotification, object: nil)
        
        if let window = self.window {
            alert.beginSheetModal(for: window) { [weak self] _ in
                self?.isShowingAlert = false
                
                NotificationCenter.default.addObserver(
                    self as Any,
                    selector: #selector(self?.closeOnFocusLoss),
                    name: NSApplication.didResignActiveNotification,
                    object: nil
                )
            }
        } else {
            alert.runModal()
            isShowingAlert = false
            
            NotificationCenter.default.addObserver(
                self,
                selector: #selector(closeOnFocusLoss),
                name: NSApplication.didResignActiveNotification,
                object: nil
            )
        }
    }

    private func saveEditedItem(originalItem: ClipboardItem, newText: String, at index: Int) {
        Logger.log("saveEditedItem called - index: \(index), text length: \(newText.count)", category: Logger.clipboard)
        
        let updatedItem: ClipboardItem
        
        switch originalItem {
        case .text:
            Logger.log("Updating text item", category: Logger.clipboard)
            updatedItem = .text(newText)
        case .richText:
            Logger.log("Updating rich text item", category: Logger.clipboard)
            let attributedString = NSAttributedString(string: newText)
            if let rtfData = try? attributedString.data(from: NSRange(location: 0, length: attributedString.length), documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf]) {
                updatedItem = .richText(rtfData)
            } else {
                updatedItem = .text(newText)
            }
        case .code(_, let metadata):
            Logger.log("Updating code item", category: Logger.clipboard)
            updatedItem = .code(newText, metadata)
        case .url:
            Logger.log("Updating URL item", category: Logger.clipboard)
            updatedItem = .url(newText, nil)
        case .image, .file:
            Logger.log("Attempted to save edit for non-editable item type", level: .error, category: Logger.clipboard)
            return
        }
        
        Logger.log("Calling clipboardManager.updateItem", category: Logger.clipboard)
        clipboardManager.updateItem(originalItem, with: updatedItem) { [weak self] in
            guard let self = self else { return }
            Logger.log("Refreshing UI", category: Logger.clipboard)
            self.rebuildDataSource()
            self.tableView?.reloadData()
            
            if index < self.rows.count {
                self.setSelection(index)
            }
            
            Logger.log("Successfully edited clipboard item", category: Logger.clipboard)
        }
    }

    // MARK: - Image Preview

    func previewImageIfSelected(at index: Int) {
        guard index >= 0 && index < rows.count else { return }
        guard case .item(let item, _, _) = rows[index] else { return }
        
        guard case .image(let imageData) = item else { return }
        
        let isJPEG = imageData.count >= 3 && imageData[0] == 0xFF && imageData[1] == 0xD8 && imageData[2] == 0xFF
        
        let tempURL: URL
        if isJPEG {
            tempURL = FileManager.default.temporaryDirectory.appendingPathComponent("clipboard_preview_\(UUID().uuidString).jpg")
            do {
                try imageData.write(to: tempURL)
            } catch {
                Logger.log("Failed to write JPEG preview: \(error)", level: .error, category: Logger.ui)
                return
            }
        } else {
            guard let image = NSImage(data: imageData) else { return }
            tempURL = FileManager.default.temporaryDirectory.appendingPathComponent("clipboard_preview_\(UUID().uuidString).png")
            
            guard let tiffData = image.tiffRepresentation,
                  let bitmapImage = NSBitmapImageRep(data: tiffData),
                  let pngData = bitmapImage.representation(using: .png, properties: [:]) else {
                return
            }
            
            do {
                try pngData.write(to: tempURL)
            } catch {
                Logger.log("Failed to write PNG preview: \(error)", level: .error, category: Logger.ui)
                return
            }
        }
        
        NSWorkspace.shared.open(tempURL)
        
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(5.0))
            try? FileManager.default.removeItem(at: tempURL)
        }
    }

    // MARK: - Pin Label Editing

    func editPinLabel(at index: Int) {
        guard index >= 0 && index < rows.count,
              case .item(let item, true, let currentLabel) = rows[index],
              let tableView,
              let cellView = tableView.view(atColumn: 0, row: index, makeIfNecessary: false)
        else { return }
        
        labelPopover?.performClose(nil)
        
        let popover = NSPopover()
        popover.behavior = .semitransient
        popover.animates = true
        
        let viewController = NSViewController()
        let container = NSView(frame: NSRect(x: 0, y: 0, width: 240, height: 40))
        
        let textField = NSTextField()
        textField.placeholderString = "Add a label…"
        textField.stringValue = currentLabel ?? ""
        textField.font = .systemFont(ofSize: NSFont.systemFontSize)
        textField.isBordered = true
        textField.bezelStyle = .roundedBezel
        textField.focusRingType = .exterior
        textField.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(textField)
        
        NSLayoutConstraint.activate([
            textField.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 12),
            textField.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -12),
            textField.centerYAnchor.constraint(equalTo: container.centerYAnchor),
        ])
        
        viewController.view = container
        popover.contentViewController = viewController
        
        let delegate = LabelEditDelegate(item: item, clipboardManager: clipboardManager) { [weak self] in
            Task { @MainActor in
                self?.labelPopover?.performClose(nil)
                self?.labelPopover = nil
                self?.rebuildDataSource()
                self?.tableView?.reloadData()
            }
        }
        textField.delegate = delegate
        objc_setAssociatedObject(popover, &Self.labelDelegateKey, delegate, .OBJC_ASSOCIATION_RETAIN)
        
        popover.show(relativeTo: cellView.bounds, of: cellView, preferredEdge: .maxY)
        labelPopover = popover
        textField.selectText(nil)
    }

    private static var labelDelegateKey: UInt8 = 0
    
    // MARK: - Collection Switching
    
    @MainActor func switchToNextCollection() {
        let collections = clipboardManager.getCollections()
        guard collections.count > 1 else { return }
        let activeId = clipboardManager.activeCollectionId
        guard let currentIndex = collections.firstIndex(where: { $0.id == activeId }) else { return }
        let nextIndex = (currentIndex + 1) % collections.count
        clipboardManager.setActiveCollection(id: collections[nextIndex].id)
        if !UserDefaults.standard.disableHapticFeedback {
            NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .default)
        }
    }
    
    @MainActor func switchToPreviousCollection() {
        let collections = clipboardManager.getCollections()
        guard collections.count > 1 else { return }
        let activeId = clipboardManager.activeCollectionId
        guard let currentIndex = collections.firstIndex(where: { $0.id == activeId }) else { return }
        let previousIndex = (currentIndex - 1 + collections.count) % collections.count
        clipboardManager.setActiveCollection(id: collections[previousIndex].id)
        if !UserDefaults.standard.disableHapticFeedback {
            NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .default)
        }
    }
}

// MARK: - Pin Label Editing Delegate

final class LabelEditDelegate: NSObject, NSTextFieldDelegate {
    private let item: ClipboardItem
    private let clipboardManager: ClipboardManager
    private let onDismiss: () -> Void
    
    init(item: ClipboardItem, clipboardManager: ClipboardManager, onDismiss: @escaping () -> Void) {
        self.item = item
        self.clipboardManager = clipboardManager
        self.onDismiss = onDismiss
    }
    
    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        if commandSelector == #selector(NSResponder.insertNewline(_:)) {
            let text = control.stringValue
            clipboardManager.setPinLabel(for: item, label: text.isEmpty ? nil : text)
            onDismiss()
            return true
        }
        if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
            onDismiss()
            return true
        }
        return false
    }
}
