import Cocoa

class ClipboardWindowController: NSWindowController, NSWindowDelegate, NSToolbarDelegate, NSTableViewDataSource, NSTableViewDelegate {
    private let clipboardManager: ClipboardManager
    private var tableView: NSTableView?
    private var scrollView: NSScrollView?
    private let toolbarIdentifier = NSToolbar.Identifier("ClipboardToolbar")
    private var isShowingAlert = false
    private let lockedWidth: CGFloat = 320
    private var anchorMinXDuringResize: CGFloat?
    private var selectedIndex: Int = -1
    
    // Virtual scrolling properties
    private let initialLoadCount = 30
    private let loadMoreThreshold: CGFloat = 200 // Load more when within 200px of bottom
    private let batchSize = 20 // Load 20 more items each time
    private var displayedUnpinnedCount = 30 // How many unpinned items we're showing
    private var allItems: [ClipboardItem] = []
    private var pinnedItems: [ClipboardItem] = []
    private var unpinnedItems: [ClipboardItem] = []
    private var totalUnpinnedCount = 0 // Total available unpinned items
    private var isLoadingMore = false
    private var shouldSelectFirstAfterRefresh = false // Flag to select first item after refresh
    private var scrollCheckWorkItem: DispatchWorkItem? // For debouncing scroll checks
    
    // Search properties
    private var searchField: NSSearchField?
    private var searchQuery: String = ""
    private var searchWorkItem: DispatchWorkItem?
    private var filteredPinnedItems: [ClipboardItem] = []
    private var filteredUnpinnedItems: [ClipboardItem] = []
    private let searchEngine = ClipboardSearchEngine()
    private lazy var cellFactory: ClipboardCellFactory = ClipboardCellFactory(target: self)
    
    // Menu button properties
    private var menuButton: NSButton?
    private var deleteButton: NSButton?
    private var settingsButton: NSButton?
    private var closeButton: NSButton?
    private var menuButtonsContainer: NSView?
    private var isMenuExpanded = false
    private var searchFieldTrailingConstraint: NSLayoutConstraint?
    
    // Table structure: [Section Headers + Items]
    private enum RowType {
        case sectionHeader(String, String) // title, systemSymbol
        case divider
        case item(ClipboardItem, Bool) // item, isPinned
        case emptyState
    }
    private var rows: [RowType] = []
    
    init(clipboardManager: ClipboardManager) {
        Logger.log("Initializing ClipboardWindowController", category: Logger.ui)
        self.clipboardManager = clipboardManager

        // Configure panel according to HIG
        let window = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 320, height: 400),
            styleMask: [.titled, .closable, .resizable, .nonactivatingPanel, .fullSizeContentView, .unifiedTitleAndToolbar],
            backing: .buffered,
            defer: false
        )
        
        window.level = .floating
        window.title = "Clipboard History"
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        window.hidesOnDeactivate = false
        window.backgroundColor = .clear
        window.isOpaque = false
        // Lock width (320pt) but keep height resizable
        window.minSize = NSSize(width: lockedWidth, height: 240)
        window.maxSize = NSSize(width: lockedWidth, height: 1000)
        
        // Tahoe-style toolbar and titlebar configuration
        if #available(macOS 11.0, *) {
            window.titlebarSeparatorStyle = .none
            window.toolbarStyle = .unified
        }
        
        // Center the panel on first show
        if let screenFrame = NSScreen.main?.visibleFrame {
            let x = screenFrame.midX - window.frame.width/2
            let y = screenFrame.midY - window.frame.height/2
            window.setFrameOrigin(NSPoint(x: x, y: y))
        }
        
        super.init(window: window)
        window.delegate = self
        
        // Setup toolbar
        let toolbar = NSToolbar(identifier: toolbarIdentifier)
        toolbar.delegate = self
        toolbar.displayMode = .iconOnly
        toolbar.allowsUserCustomization = false
        if #available(macOS 15.0, *) {
            // showsBaselineSeparator is no longer supported on macOS 15+
        } else {
            toolbar.showsBaselineSeparator = false
        }
        window.toolbar = toolbar
        
        // Apply Liquid Glass after toolbar is attached
        LiquidGlass.applyTo(window: window)
        
        setupUI()
        
        // Setup keyboard event monitoring
        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            return self?.handleKeyDown(event) ?? event
        }
        
        // Observe clipboard history updates
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(refreshUI),
            name: .clipboardHistoryUpdated,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(refreshUI),
            name: .clipboardHistoryDidChange,
            object: nil
        )
        
        Logger.log("ClipboardWindowController initialization complete", category: Logger.ui)
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    deinit {
        Logger.log("ClipboardWindowController being deallocated", category: Logger.ui)
        if let scrollView = self.scrollView {
            NotificationCenter.default.removeObserver(self, name: NSView.boundsDidChangeNotification, object: scrollView.contentView)
        }
        NotificationCenter.default.removeObserver(self)
    }

    // Anchor left edge during vertical live resize to prevent horizontal drift
    func windowWillStartLiveResize(_ notification: Notification) {
        anchorMinXDuringResize = window?.frame.minX
    }
    
    func windowDidEndLiveResize(_ notification: Notification) {
        anchorMinXDuringResize = nil
    }
    
    func windowDidResize(_ notification: Notification) {
        guard let minX = anchorMinXDuringResize, let win = window else { return }
        let current = win.frame
        if abs(current.minX - minX) > 0.5 {
            // Only move horizontally; do not change size
            win.setFrameOrigin(NSPoint(x: minX, y: current.origin.y))
        }
    }

    @objc private func refreshUI(_ notification: Notification) {
        Logger.log("Refreshing clipboard history UI", category: Logger.ui)
        
        if window?.isVisible == true {
            // Rebuild search index when data changes
            let allPinned = clipboardManager.getPinnedItems()
            let allUnpinned = clipboardManager.getUnpinnedHistory()
            searchEngine.buildIndex(from: allPinned + allUnpinned)
            
            rebuildDataSource()
            tableView?.reloadData()
            
            // If we just copied something via keyboard, select the first item
            if shouldSelectFirstAfterRefresh {
                shouldSelectFirstAfterRefresh = false
                DispatchQueue.main.async { [weak self] in
                    self?.selectFirstItem()
                }
            } else {
                scrollToTop()
            }
        }
    }
    
    private func selectFirstItem() {
        // When searching, select first item overall (could be pinned or unpinned)
        // When not searching, prefer first unpinned item but fallback to any first item
        if !searchQuery.isEmpty {
            // Search mode: select first item (pinned or unpinned)
            for (index, row) in rows.enumerated() {
                if case .item = row {
                    setSelection(index)
                    return
                }
            }
            } else {
            // Normal mode: find first unpinned (Recent section) item row
            var foundRecentSection = false
            for (index, row) in rows.enumerated() {
                // Check if we've reached the Recent section
                if case .sectionHeader(let title, _) = row, title == "Recent" {
                    foundRecentSection = true
                    continue
                }
                
                // If we're in the Recent section and found an item, select it
                if foundRecentSection, case .item(_, let isPinned) = row, !isPinned {
                    setSelection(index)
                    return
                }
            }
            
            // Fallback: if no Recent items found, select the first item overall
            for (index, row) in rows.enumerated() {
                if case .item = row {
                    setSelection(index)
            return
        }
            }
        }
    }
    
    private func rebuildDataSource() {
        // Get latest data
        let allPinned = clipboardManager.getPinnedItems()
        let allUnpinned = clipboardManager.getUnpinnedHistory()
        
        // Apply search filter if active
        if searchQuery.isEmpty {
            // No search - show normal view with initial load count
            pinnedItems = allPinned
            unpinnedItems = Array(allUnpinned.prefix(displayedUnpinnedCount))
            totalUnpinnedCount = allUnpinned.count
        } else {
            // Search active - use filtered results
            pinnedItems = filteredPinnedItems
            unpinnedItems = filteredUnpinnedItems
            totalUnpinnedCount = filteredUnpinnedItems.count
        }
        
        allItems = pinnedItems + unpinnedItems
        
        // Build rows structure
        rows.removeAll()
        
        
        if pinnedItems.isEmpty && unpinnedItems.isEmpty {
            rows.append(.emptyState)
            return
        }
        
        // Add pinned section
        if !pinnedItems.isEmpty {
            rows.append(.sectionHeader("Pinned", "pin"))
            for item in pinnedItems {
                rows.append(.item(item, true))
            }
            rows.append(.divider)
        }
        
        // Add recent section
        if !unpinnedItems.isEmpty {
            let sectionTitle = searchQuery.isEmpty ? "Recent" : "Results"
            rows.append(.sectionHeader(sectionTitle, "clock.arrow.circlepath"))
            for item in unpinnedItems {
                rows.append(.item(item, false))
            }
        } else if !pinnedItems.isEmpty {
            rows.append(.sectionHeader("Recent", "clock.arrow.circlepath"))
            rows.append(.emptyState)
        }
    }
    
    // MARK: - Search
    
    private func performSearch(_ query: String) {
        let trimmedQuery = query.trimmingCharacters(in: .whitespaces).lowercased()
        searchQuery = trimmedQuery
        
        guard !trimmedQuery.isEmpty else {
            // Clear search - reset to initial load state
            filteredPinnedItems = []
            filteredUnpinnedItems = []
            displayedUnpinnedCount = initialLoadCount // Reset to initial load count
            rebuildDataSource()
            tableView?.reloadData()
            scrollToTop()
            return
        }
        
        // Get all items
        let allPinned = clipboardManager.getPinnedItems()
        let allUnpinned = clipboardManager.getUnpinnedHistory()
        
        // Perform search using search engine
        let results = searchEngine.search(query: trimmedQuery, pinnedItems: allPinned, unpinnedItems: allUnpinned)
        
        filteredPinnedItems = results.pinned
        filteredUnpinnedItems = results.unpinned
        
        // Reset displayed count for search results
        displayedUnpinnedCount = filteredUnpinnedItems.count
        
        rebuildDataSource()
        tableView?.reloadData()
        scrollToTop()
    }
    
    private func loadMoreItems() {
        guard !isLoadingMore else { return }
        guard displayedUnpinnedCount < totalUnpinnedCount else { return }
        
        isLoadingMore = true
        
        // Save current selection info BEFORE any changes
        let currentlySelectedIndex = selectedIndex
        var currentlySelectedItem: ClipboardItem?
        if currentlySelectedIndex >= 0 && currentlySelectedIndex < rows.count,
           case .item(let item, _) = rows[currentlySelectedIndex] {
            currentlySelectedItem = item
        }
        
        // Calculate how many more items to load
        let remainingItems = totalUnpinnedCount - displayedUnpinnedCount
        let itemsToLoad = min(batchSize, remainingItems)
        
        // Get the old row count before adding items
        let oldRowCount = rows.count
        
        // Update displayed count
        displayedUnpinnedCount += itemsToLoad
        
        // Reload data
        let allUnpinned = clipboardManager.getUnpinnedHistory()
        unpinnedItems = Array(allUnpinned.prefix(displayedUnpinnedCount))
        allItems = pinnedItems + unpinnedItems
        
        // Rebuild rows
        rebuildDataSource()
        
        // Calculate new rows that were added
        let newRowCount = rows.count
        let rowsAdded = newRowCount - oldRowCount
        
        // Update table view to show new rows
        if rowsAdded > 0 {
            // Use reloadData to ensure the table view properly updates and allows scrolling
            // This is necessary because noteNumberOfRowsChanged() doesn't always trigger
            // the scroll view to update its content size properly
            tableView?.reloadData()
            
            // Restore selection after reload
            if let selectedItem = currentlySelectedItem {
                DispatchQueue.main.async { [weak self] in
                    guard let self = self else { return }
                    // Find the item in the rows
                    for (index, row) in self.rows.enumerated() {
                        if case .item(let item, _) = row, item == selectedItem {
                            self.selectedIndex = index
                            self.applySelectionHighlight()
                            break
                        }
                    }
                }
            }
        } else {
            // Fallback to reload if something went wrong
            tableView?.reloadData()
        }
        
        isLoadingMore = false
        
        Logger.log("Loaded \(itemsToLoad) more items, now showing \(displayedUnpinnedCount)/\(totalUnpinnedCount)", category: Logger.ui)
    }
    


    private func makePinButton(for item: ClipboardItem, isPinned: Bool) -> NSButton {
        let symbol = isPinned ? "pin.slash" : "pin"
        let desc = isPinned ? "Unpin" : "Pin"
        guard let image = NSImage(systemSymbolName: symbol, accessibilityDescription: desc) else {
            Logger.log("Failed to create pin button image", level: .error, category: Logger.ui)
            // Fallback to a simple button
            let button = NSButton(title: isPinned ? "Unpin" : "Pin", target: nil, action: nil)
            button.tag = pinTag(for: item)
            return button
        }
        let button = NSButton(image: image, target: nil, action: nil)
        button.isBordered = false
        button.bezelStyle = .inline
        button.contentTintColor = .tertiaryLabelColor
        button.translatesAutoresizingMaskIntoConstraints = false
        button.widthAnchor.constraint(equalToConstant: 28).isActive = true
        button.heightAnchor.constraint(equalToConstant: 28).isActive = true
        button.action = #selector(togglePin(_:))
        button.target = self
        button.tag = pinTag(for: item)
        
        // Hover tracking for pointer cursor
        let tracking = NSTrackingArea(
            rect: .zero,
            options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect],
            owner: self,
            userInfo: ["button": button]
        )
        button.addTrackingArea(tracking)
        return button
    }

    private func pinTag(for item: ClipboardItem) -> Int {
        switch item {
        case .text(let s):
            return s.hashValue
        case .image(let data):
            return data.hashValue
        case .url(let url, _):
            return url.hashValue
        case .file(let fileURL, _):
            return fileURL.path.hashValue
        case .richText(let data):
            return data.hashValue
        case .code(let code, _):
            return code.hashValue
        }
    }

    @objc private func togglePin(_ sender: NSButton) {
        let tag = sender.tag
        let all = clipboardManager.getPinnedItems() + clipboardManager.getHistory()
        if let match = all.first(where: { pinTag(for: $0) == tag }) {
            let wasPinned = clipboardManager.isPinned(match)
            clipboardManager.togglePin(match)
            
            // Smooth, subtle pin animation
            sender.wantsLayer = true
            let originalColor = sender.contentTintColor
            
            // Instant icon change
            sender.image = NSImage(systemSymbolName: wasPinned ? "pin" : "pin.slash", accessibilityDescription: wasPinned ? "Pin" : "Unpin")
            
            // Smooth color transition with subtle scale
            NSAnimationContext.runAnimationGroup({ context in
                context.duration = 0.2
                context.timingFunction = CAMediaTimingFunction(controlPoints: 0.25, 0.1, 0.25, 1.0)
                context.allowsImplicitAnimation = true
                sender.contentTintColor = wasPinned ? .secondaryLabelColor : .systemBlue
                // Very subtle scale feedback
                sender.layer?.transform = CATransform3DMakeScale(1.05, 1.05, 1.0)
            }, completionHandler: {
                // Smoothly settle back
                NSAnimationContext.runAnimationGroup({ context in
                    context.duration = 0.15
                    context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                    context.allowsImplicitAnimation = true
                    sender.layer?.transform = CATransform3DIdentity
                }, completionHandler: {
                    // Fade color back to normal after a moment
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                        NSAnimationContext.runAnimationGroup({ context in
                            context.duration = 0.2
                            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                            context.allowsImplicitAnimation = true
                            sender.contentTintColor = originalColor
                        })
                    }
                })
            })
            
            // Refresh UI
            setupUI()
            scrollToTop()
        }
    }

    // Helper to parse shortcut string and check if it matches the current key event
    private func matchesShortcut(_ shortcut: String, key: UInt16, flags: NSEvent.ModifierFlags) -> Bool {
        // Extract modifiers and key from shortcut string (e.g., "P", "⌘ P", or "⌘ ⌥ P")
        let shortcutTrimmed = shortcut.trimmingCharacters(in: .whitespaces)
        let shortcutLower = shortcutTrimmed.lowercased()
        
        // Check if it's a single key (no modifiers)
        let isSingleKey = !shortcutLower.contains("⌘") && !shortcutLower.contains("⇧") && !shortcutLower.contains("⌥") && 
                         !shortcutLower.contains("⌃") && !shortcutLower.contains("cmd") && !shortcutLower.contains("shift") && 
                         !shortcutLower.contains("option") && !shortcutLower.contains("alt") && 
                         !shortcutLower.contains("control") && !shortcutLower.contains("ctrl")
        
        if isSingleKey {
            // Single key shortcut - no modifiers should be pressed
            if flags.contains(.command) || flags.contains(.shift) || flags.contains(.option) || flags.contains(.control) {
                return false
            }
            
            // Check if the key matches
            if shortcutLower == "p" || shortcutLower == "P" {
                return key == KeyboardKey.p
            } else if shortcutLower == "u" || shortcutLower == "U" {
                return key == KeyboardKey.u
            }
            return false
        }
        
        // Multi-key shortcut with modifiers
        let requiresCommand = shortcutLower.contains("⌘") || shortcutLower.contains("cmd")
        let requiresShift = shortcutLower.contains("⇧") || shortcutLower.contains("shift")
        let requiresOption = shortcutLower.contains("⌥") || shortcutLower.contains("option") || shortcutLower.contains("alt")
        let requiresControl = shortcutLower.contains("⌃") || shortcutLower.contains("control") || shortcutLower.contains("ctrl")
        
        // Check modifier flags match
        let hasCommand = flags.contains(.command)
        let hasShift = flags.contains(.shift)
        let hasOption = flags.contains(.option)
        let hasControl = flags.contains(.control)
        
        if requiresCommand != hasCommand { return false }
        if requiresShift != hasShift { return false }
        if requiresOption != hasOption { return false }
        if requiresControl != hasControl { return false }
        
        // Extract the key character from shortcut
        var expectedKey: UInt16? = nil
        
        if shortcutLower.contains(" p") || shortcutLower.hasSuffix("p") {
            expectedKey = KeyboardKey.p
        } else if shortcutLower.contains(" u") || shortcutLower.hasSuffix("u") {
            expectedKey = KeyboardKey.u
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

    private func handleKeyDown(_ event: NSEvent) -> NSEvent? {
        guard window?.isKeyWindow == true else { return event }
        
        let key = event.keyCode
        let flags = event.modifierFlags
        let isSearchFieldFocused = searchField?.currentEditor() != nil
        
        // Cmd+F to focus search
        if key == KeyboardKey.f && flags.contains(.command) {
            // Clear previous selection highlight
            clearSelection()
            searchField?.becomeFirstResponder()
            return nil
        }
        
        // Escape to clear search if search field is focused or has text
        if key == KeyboardKey.escape {
            if let searchField = self.searchField, !searchField.stringValue.isEmpty {
                searchField.stringValue = ""
                performSearch("")
                // Move focus away from search field
                window?.makeFirstResponder(window?.contentView)
                return nil
            }
            // Otherwise, close window
            self.window?.close()
            return nil
        }
        
        // Check for pin/unpin shortcuts (only when not in search field)
        if !isSearchFieldFocused && selectedIndex >= 0 && selectedIndex < rows.count {
            // Check pin shortcut
            if matchesShortcut(UserDefaults.standard.pinShortcut, key: key, flags: flags) {
                if case .item(let item, let isPinned) = rows[selectedIndex], !isPinned {
                    clipboardManager.togglePin(item)
                    rebuildDataSource()
                    tableView?.reloadData()
                    return nil
                }
            }
            
            // Check unpin shortcut
            if matchesShortcut(UserDefaults.standard.unpinShortcut, key: key, flags: flags) {
                if case .item(let item, let isPinned) = rows[selectedIndex], isPinned {
                    clipboardManager.togglePin(item)
                    rebuildDataSource()
                    tableView?.reloadData()
                    return nil
                }
            }
        }
        
        // Handle arrow keys specially when search field is focused
        if isSearchFieldFocused {
        switch key {
            case KeyboardKey.downArrow:
                window?.makeFirstResponder(window?.contentView)
                selectedIndex = -1 // Reset selection
                selectFirstItem()
                return nil
            case KeyboardKey.upArrow:
                window?.makeFirstResponder(window?.contentView)
                selectLastItem()
                return nil
            default:
                // Let other keys (typing) work normally in search field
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
        case KeyboardKey.space:
            if selectedIndex >= 0 && selectedIndex < rows.count {
                copyItemAtIndex(selectedIndex)
            }
            return nil
        case KeyboardKey.delete:
            // Delete key: delete selected item with animation
            if selectedIndex >= 0 && selectedIndex < rows.count {
                deleteItemAtIndex(selectedIndex, animated: true)
            }
            return nil
        case KeyboardKey.o:
            // O key: preview image (if selected item is an image)
            if selectedIndex >= 0 && selectedIndex < rows.count {
                previewImageIfSelected(at: selectedIndex)
            }
            return nil
        default:
            return event
        }
    }
    
    private func previewImageIfSelected(at index: Int) {
        guard index >= 0 && index < rows.count else { return }
        guard case .item(let item, _) = rows[index] else { return }
        
        // Only preview images
        guard case .image(let imageData) = item else { return }
        
        // Try to detect if the data is already JPEG (which is how we store it)
        // JPEG files start with FF D8 FF
        let isJPEG = imageData.count >= 3 && imageData[0] == 0xFF && imageData[1] == 0xD8 && imageData[2] == 0xFF
        
        let tempURL: URL
        if isJPEG {
            // Write JPEG data directly to preserve quality (no conversion)
            tempURL = FileManager.default.temporaryDirectory.appendingPathComponent("clipboard_preview_\(UUID().uuidString).jpg")
            do {
                try imageData.write(to: tempURL)
            } catch {
                Logger.log("Failed to write JPEG preview: \(error)", level: .error, category: Logger.ui)
                return
            }
        } else {
            // Fallback: convert to high-quality PNG if not JPEG
            guard let image = NSImage(data: imageData) else { return }
            tempURL = FileManager.default.temporaryDirectory.appendingPathComponent("clipboard_preview_\(UUID().uuidString).png")
            
            // Use the best quality representation available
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
        
        // Use Quick Look to preview
        NSWorkspace.shared.open(tempURL)
        
        // Clean up temp file after a delay
        DispatchQueue.main.asyncAfter(deadline: .now() + 5.0) {
            try? FileManager.default.removeItem(at: tempURL)
        }
    }
    
    private func selectLastItem() {
        // Find the last selectable item row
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
        
        // Find next selectable row (item rows only)
        var nextIndex = selectedIndex + 1
        while nextIndex < rows.count {
            if case .item = rows[nextIndex] {
                setSelection(nextIndex)
            playNavigationFeedback()
                
                // Check if we're near the end and should load more items
                checkAndLoadMoreIfNeeded(currentIndex: nextIndex)
                return
            }
            nextIndex += 1
        }
        
        // If we've reached the end of loaded items but there are more to load, load them (only if not searching)
        if searchQuery.isEmpty && displayedUnpinnedCount < totalUnpinnedCount && !isLoadingMore {
            loadMoreItems()
        }
    }
    
    private func checkAndLoadMoreIfNeeded(currentIndex: Int) {
        // If we're within 5 items of the end, proactively load more (only if not searching)
        guard searchQuery.isEmpty else { return }
        let itemsFromEnd = rows.count - currentIndex
        if itemsFromEnd <= 5 && displayedUnpinnedCount < totalUnpinnedCount && !isLoadingMore {
            loadMoreItems()
        }
    }
    
    private func selectPrevious() {
        guard !rows.isEmpty else { return }
        
        if selectedIndex == -1 {
            // No selection, select first item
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
            // Find previous selectable row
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
    
    // Helper method to check setting fresh each time
    private func playNavigationFeedback() {
        // Check the setting - synchronize first to get latest value
        UserDefaults.standard.synchronize()
        let isDisabled = UserDefaults.standard.disableHapticFeedback
        
        if !isDisabled {
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .default)
        }
    }
    
    private func clearSelection() {
        guard let tableView = self.tableView else { return }
        
        // Clear previous selection highlight with smooth animation
        if selectedIndex >= 0 && selectedIndex < rows.count {
            if let rowView = tableView.rowView(atRow: selectedIndex, makeIfNecessary: false) {
                NSAnimationContext.runAnimationGroup { context in
                    context.duration = 0.15
                    context.allowsImplicitAnimation = true
                    for subview in rowView.subviews {
                        subview.layer?.backgroundColor = NSColor.clear.cgColor
                    }
                }
            }
        }
        
        selectedIndex = -1
    }
    
    private func setSelection(_ index: Int) {
        guard let tableView = self.tableView else { return }
        
        // Clear previous selection
        if selectedIndex >= 0 && selectedIndex < rows.count {
            if let rowView = tableView.rowView(atRow: selectedIndex, makeIfNecessary: false) {
                for subview in rowView.subviews {
                    subview.layer?.backgroundColor = NSColor.clear.cgColor
                }
            }
        }
        
        selectedIndex = index
        
        // Highlight new selection
        if selectedIndex >= 0 && selectedIndex < rows.count {
            // Scroll to make it visible
            tableView.scrollRowToVisible(selectedIndex)
            
            // Apply highlight asynchronously to avoid layout recursion
            DispatchQueue.main.async { [weak self] in
                self?.applySelectionHighlight()
            }
            
            // Keep window as first responder to maintain keyboard control
            window?.makeFirstResponder(window?.contentView)
        }
    }
    
    private func applySelectionHighlight() {
        guard let tableView = self.tableView,
              selectedIndex >= 0 && selectedIndex < rows.count else { return }
        
        // Get or create the row view
        if let rowView = tableView.rowView(atRow: selectedIndex, makeIfNecessary: true) {
            // Enhanced selection highlight with better visual feedback
            // Use controlAccentColor for beautiful, modern selection
            let accentColor = NSColor.controlAccentColor.withAlphaComponent(0.15)
            for subview in rowView.subviews {
                subview.layer?.backgroundColor = accentColor.cgColor
                // Add subtle animation for smooth selection feedback
                NSAnimationContext.runAnimationGroup { context in
                    context.duration = 0.15
                    context.allowsImplicitAnimation = true
                    subview.layer?.backgroundColor = accentColor.cgColor
                }
            }
        }
    }
    
    private func copyItemAtIndex(_ index: Int) {
        guard index >= 0 && index < rows.count else { return }
        guard case .item(let item, _) = rows[index] else { return }
        
        // Set flag to select first item after the clipboard update causes a refresh
        shouldSelectFirstAfterRefresh = true
        
        // Tell clipboard manager to ignore the next pasteboard change and move this item to top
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
            // Copy file for drag & drop (highest priority - allows dragging files)
            NSPasteboard.general.clearContents()
            // Write file URL for drag & drop operations
            let success = NSPasteboard.general.writeObjects([fileURL as NSPasteboardWriting])
            if success {
                // Also set file path as string for text-based pasting
                NSPasteboard.general.setString(fileURL.path, forType: .string)
            } else {
                // Fallback: if writeObjects fails, just copy path as string
                Logger.log("Failed to write file URL to pasteboard, falling back to path string", level: .warning, category: Logger.clipboard)
                NSPasteboard.general.setString(fileURL.path, forType: .string)
            }
        case .richText(let data):
            // Restore NSAttributedString and copy as RTF
            if let attributedString = try? NSKeyedUnarchiver.unarchivedObject(ofClass: NSAttributedString.self, from: data) {
                if let rtfData = attributedString.rtf(from: NSRange(location: 0, length: attributedString.length), documentAttributes: [:]) {
                    NSPasteboard.general.setData(rtfData, forType: .rtf)
                }
                // Also set plain text fallback
                NSPasteboard.general.setString(attributedString.string, forType: .string)
            }
        case .code(let code, _):
            NSPasteboard.general.setString(code, forType: .string)
        }
        
        if !UserDefaults.standard.disableHapticFeedback {
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .default)
        }
        Logger.log("Item copied via keyboard", category: Logger.clipboard)
        
        // Find and animate the copy button (same as mouse click)
        let itemTag = pinTag(for: item)
        if let tableView = self.tableView,
           let rowView = tableView.rowView(atRow: index, makeIfNecessary: false),
           let copyButton = findCopyButton(in: rowView, withTag: itemTag),
           let originalImage = copyButton.image {
            // Smooth, subtle animation - instant icon change with gentle scale
            copyButton.wantsLayer = true
            
            // Instant icon and color change (no delay)
            copyButton.image = NSImage(systemSymbolName: "checkmark.circle.fill", accessibilityDescription: "Copied")
            
            // Smooth color transition
            NSAnimationContext.runAnimationGroup({ context in
                context.duration = 0.2
                context.timingFunction = CAMediaTimingFunction(controlPoints: 0.25, 0.1, 0.25, 1.0)
                context.allowsImplicitAnimation = true
                copyButton.contentTintColor = .systemGreen
                // Very subtle scale - just a hint of feedback
                copyButton.layer?.transform = CATransform3DMakeScale(1.05, 1.05, 1.0)
            }, completionHandler: {
                // Smoothly settle back to normal
                NSAnimationContext.runAnimationGroup({ context in
                    context.duration = 0.15
                    context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                    context.allowsImplicitAnimation = true
                    copyButton.layer?.transform = CATransform3DIdentity
                })
            })
            
            // After delay, smoothly revert to original icon
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                NSAnimationContext.runAnimationGroup({ context in
                    context.duration = 0.2
                    context.timingFunction = CAMediaTimingFunction(controlPoints: 0.25, 0.1, 0.25, 1.0)
                    context.allowsImplicitAnimation = true
                    copyButton.image = originalImage
                    copyButton.contentTintColor = .secondaryLabelColor
                })
            }
        }
        
        // Close window if setting is enabled (smooth close after animation starts)
        if UserDefaults.standard.closeAppOnCopy {
            // Small delay to let the copy animation start, then close smoothly
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                self.window?.close()
            }
        }
    }
    
    private func findCopyButton(in view: NSView, withTag tag: Int) -> NSButton? {
        // Recursively search for the copy button with matching tag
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
    
    private func deleteItemAtIndex(_ index: Int, animated: Bool = true) {
        guard index >= 0 && index < rows.count else { return }
        guard case .item(let item, _) = rows[index] else { return }
        guard let tableView = self.tableView else { return }
        
        // Get the row view for animation
        guard let rowView = tableView.rowView(atRow: index, makeIfNecessary: false),
              let cellView = rowView.subviews.first else {
            // Fallback: delete immediately if we can't find the view
            clipboardManager.deleteItem(item)
            rebuildDataSource()
            tableView.reloadData()
            adjustSelectionAfterDeletion(at: index)
            return
        }
        
        if animated {
            // Store the original frame for animation
            let originalFrame = cellView.frame
            
            // Ensure layer backing for smooth transforms
            cellView.wantsLayer = true
            
            // Use transform and opacity for smooth animation without breaking constraints
            NSAnimationContext.runAnimationGroup({ context in
                context.duration = 0.3
                context.allowsImplicitAnimation = true
                context.timingFunction = CAMediaTimingFunction(controlPoints: 0.25, 0.1, 0.25, 1.0)
                
                // Fade out using layer opacity (smooth and doesn't break constraints)
                cellView.layer?.opacity = 0.0
                
                // Slide right using transform (doesn't affect Auto Layout constraints)
                cellView.layer?.transform = CATransform3DMakeTranslation(originalFrame.width + 50, 0, 0)
                
                // Fade out row view
                rowView.alphaValue = 0
                
            }, completionHandler: { [weak self] in
                guard let self = self else { return }
                
                // Restore view state (for reuse) - reset transforms
                cellView.layer?.opacity = 1.0
                cellView.layer?.transform = CATransform3DIdentity
                rowView.alphaValue = 1.0
                
                // Actually delete the item after animation
                self.clipboardManager.deleteItem(item)
                self.rebuildDataSource()
                tableView.reloadData()
                self.adjustSelectionAfterDeletion(at: index)
            })
        } else {
            // Immediate deletion (no animation)
            clipboardManager.deleteItem(item)
            rebuildDataSource()
            tableView.reloadData()
            adjustSelectionAfterDeletion(at: index)
        }
    }
    
    private func adjustSelectionAfterDeletion(at deletedIndex: Int) {
        // Adjust selection after deletion
        if deletedIndex < rows.count {
            // Stay on the same index (which now shows the next item)
            DispatchQueue.main.async { [weak self] in
                self?.setSelection(deletedIndex)
            }
        } else if !rows.isEmpty {
            // If we deleted the last item, select the new last item
            DispatchQueue.main.async { [weak self] in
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
            // No items left
            selectedIndex = -1
            tableView?.deselectAll(nil)
        }
    }


    @objc private func copyItem(_ sender: NSButton) {
        let tag = sender.tag
        let all = clipboardManager.getPinnedItems() + clipboardManager.getUnpinnedHistory()
        guard let item = all.first(where: { pinTag(for: $0) == tag }) else {
            Logger.log("Copy action: item not found for tag \(tag)", level: .error, category: Logger.clipboard)
            return
        }
        
        // Tell clipboard manager to ignore the next pasteboard change and move this item to top
        clipboardManager.ignoreNextPasteboardChange(moveToTop: item)
        
        NSPasteboard.general.clearContents()
        
        switch item {
        case .text(let text):
            Logger.log("Copying text item to clipboard", category: Logger.clipboard)
            NSPasteboard.general.setString(text, forType: .string)
        case .image(let imageData):
            Logger.log("Copying image item to clipboard", category: Logger.clipboard)
            NSPasteboard.general.setData(imageData, forType: .tiff)
        case .url(let urlString, _):
            Logger.log("Copying URL item to clipboard", category: Logger.clipboard)
            NSPasteboard.general.setString(urlString, forType: .string)
        case .file(let fileURL, _):
            Logger.log("Copying file item to clipboard", category: Logger.clipboard)
            // Copy file for drag & drop (highest priority - allows dragging files)
            NSPasteboard.general.clearContents()
            // Write file URL for drag & drop operations
            let success = NSPasteboard.general.writeObjects([fileURL as NSPasteboardWriting])
            if success {
                // Also set file path as string for text-based pasting
                NSPasteboard.general.setString(fileURL.path, forType: .string)
            } else {
                // Fallback: if writeObjects fails, just copy path as string
                Logger.log("Failed to write file URL to pasteboard, falling back to path string", level: .warning, category: Logger.clipboard)
                NSPasteboard.general.setString(fileURL.path, forType: .string)
            }
        case .richText(let data):
            Logger.log("Copying rich text item to clipboard", category: Logger.clipboard)
            // Restore NSAttributedString and copy as RTF
            if let attributedString = try? NSKeyedUnarchiver.unarchivedObject(ofClass: NSAttributedString.self, from: data) {
                if let rtfData = attributedString.rtf(from: NSRange(location: 0, length: attributedString.length), documentAttributes: [:]) {
                    NSPasteboard.general.setData(rtfData, forType: .rtf)
                }
                // Also set plain text fallback
                NSPasteboard.general.setString(attributedString.string, forType: .string)
            }
        case .code(let code, _):
            Logger.log("Copying code item to clipboard", category: Logger.clipboard)
            NSPasteboard.general.setString(code, forType: .string)
        }
        
        if !UserDefaults.standard.disableHapticFeedback {
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .default)
        }
        
        if let originalImage = sender.image {
            // Smooth, subtle animation - instant icon change with gentle scale
            sender.wantsLayer = true
            
            // Instant icon and color change (no delay)
            sender.image = NSImage(systemSymbolName: "checkmark.circle.fill", accessibilityDescription: "Copied")
            
            // Smooth color transition
            NSAnimationContext.runAnimationGroup({ context in
                context.duration = 0.2
                context.timingFunction = CAMediaTimingFunction(controlPoints: 0.25, 0.1, 0.25, 1.0)
                context.allowsImplicitAnimation = true
            sender.contentTintColor = .systemGreen
                // Very subtle scale - just a hint of feedback
                sender.layer?.transform = CATransform3DMakeScale(1.05, 1.05, 1.0)
            }, completionHandler: {
                // Smoothly settle back to normal
                NSAnimationContext.runAnimationGroup({ context in
                    context.duration = 0.15
                    context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                    context.allowsImplicitAnimation = true
                    sender.layer?.transform = CATransform3DIdentity
                })
            })
            
            // After delay, smoothly revert to original icon
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                NSAnimationContext.runAnimationGroup({ context in
                    context.duration = 0.2
                    context.timingFunction = CAMediaTimingFunction(controlPoints: 0.25, 0.1, 0.25, 1.0)
                    context.allowsImplicitAnimation = true
                sender.image = originalImage
                sender.contentTintColor = .secondaryLabelColor
                })
            }
        }
        
        Logger.log("Item copied successfully", category: Logger.clipboard)
        
        // Close window if setting is enabled (smooth close after animation starts)
        if UserDefaults.standard.closeAppOnCopy {
            // Small delay to let the copy animation start, then close smoothly
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                self.window?.close()
            }
        }
    }

    private func setupUI() {
        guard let hostView = LiquidGlass.contentHost(in: window?.contentView) else { return }
        
        // Ensure layer is enabled for animations
        hostView.wantsLayer = true
        
        // Reset selection
        selectedIndex = -1

        // Rebuild data source
        rebuildDataSource()
        
        // Create table view
        let tableView = NSTableView()
        tableView.style = .plain
        tableView.rowSizeStyle = .default
        tableView.backgroundColor = .clear
        tableView.selectionHighlightStyle = .none
        tableView.headerView = nil
        // Enhanced spacing between rows for better visual separation
        tableView.intercellSpacing = NSSize(width: 0, height: 10)
        tableView.dataSource = self
        tableView.delegate = self
        // Set up double-click action for image preview
        tableView.doubleAction = #selector(handleDoubleClick(_:))
        tableView.target = self
        
        // Add single column (accounting for side padding: 320 - 20)
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("ClipboardColumn"))
        column.width = 300
        column.resizingMask = [] // Prevent column resizing
        tableView.addTableColumn(column)
        
        self.tableView = tableView
        
        // Create scroll view
        let scrollView = NSScrollView()
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.horizontalScrollElasticity = .none
        scrollView.verticalScrollElasticity = .automatic
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.borderType = .noBorder
        scrollView.scrollerStyle = .overlay
        scrollView.backgroundColor = .clear
        scrollView.drawsBackground = false
        scrollView.documentView = tableView
        
        // Completely disable horizontal scrolling by constraining table view width
        tableView.translatesAutoresizingMaskIntoConstraints = false
        // Lock table view width to scroll view width to prevent horizontal scrolling
        tableView.widthAnchor.constraint(equalTo: scrollView.widthAnchor).isActive = true
        
        scrollView.contentView.postsBoundsChangedNotifications = true
        
        self.scrollView = scrollView

        // Add scroll notification observer for infinite scrolling
        NotificationCenter.default.removeObserver(self, name: NSView.boundsDidChangeNotification, object: scrollView.contentView)
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(scrollViewDidScroll(_:)),
            name: NSView.boundsDidChangeNotification,
            object: scrollView.contentView
        )

        // Create search field with enhanced styling
        let searchField = NSSearchField()
        searchField.placeholderString = "Search clipboard..."
        searchField.sendsWholeSearchString = false
        searchField.sendsSearchStringImmediately = false
        searchField.target = self
        searchField.action = #selector(searchFieldChanged(_:))
        searchField.translatesAutoresizingMaskIntoConstraints = false
        searchField.stringValue = searchQuery // Sync with current search state
        
        // Enhanced search field styling for 2025 design
        searchField.font = .systemFont(ofSize: NSFont.systemFontSize)
        searchField.focusRingType = .none // Modern Apple apps don't use focus rings
        searchField.wantsLayer = true // Enable layer for smooth animations
        if #available(macOS 11.0, *) {
            searchField.controlSize = .regular
        }
        
        self.searchField = searchField
        
        // Create three-dots menu button with liquid glass styling
        let menuButton = NSButton()
        menuButton.image = NSImage(systemSymbolName: "ellipsis", accessibilityDescription: "Menu")
        menuButton.imagePosition = .imageOnly
        menuButton.isBordered = false
        menuButton.bezelStyle = .regularSquare
        menuButton.target = self
        menuButton.action = #selector(toggleMenu)
        menuButton.translatesAutoresizingMaskIntoConstraints = false
        menuButton.contentTintColor = .labelColor
        menuButton.wantsLayer = true
        self.menuButton = menuButton
        
        // Create menu buttons container (initially hidden)
        let menuButtonsContainer = NSView()
        menuButtonsContainer.translatesAutoresizingMaskIntoConstraints = false
        menuButtonsContainer.wantsLayer = true
        menuButtonsContainer.layer?.backgroundColor = .clear
        menuButtonsContainer.isHidden = true
        self.menuButtonsContainer = menuButtonsContainer
        
        // Create Delete button with liquid glass styling
        let deleteButton = NSButton()
        deleteButton.image = NSImage(systemSymbolName: "trash", accessibilityDescription: "Delete")
        deleteButton.imagePosition = .imageOnly
        deleteButton.isBordered = false
        deleteButton.bezelStyle = .regularSquare
        deleteButton.target = self
        deleteButton.action = #selector(clearHistory)
        deleteButton.translatesAutoresizingMaskIntoConstraints = false
        deleteButton.contentTintColor = .labelColor
        deleteButton.wantsLayer = true
        self.deleteButton = deleteButton
        
        // Create Settings button with liquid glass styling
        let settingsButton = NSButton()
        settingsButton.image = NSImage(systemSymbolName: "gear", accessibilityDescription: "Settings")
        settingsButton.imagePosition = .imageOnly
        settingsButton.isBordered = false
        settingsButton.bezelStyle = .regularSquare
        settingsButton.target = self
        settingsButton.action = #selector(openSettings)
        settingsButton.translatesAutoresizingMaskIntoConstraints = false
        settingsButton.contentTintColor = .labelColor
        settingsButton.wantsLayer = true
        self.settingsButton = settingsButton
        
        // Create Close button with liquid glass styling
        let closeButton = NSButton()
        closeButton.image = NSImage(systemSymbolName: "xmark", accessibilityDescription: "Close")
        closeButton.imagePosition = .imageOnly
        closeButton.isBordered = false
        closeButton.bezelStyle = .regularSquare
        closeButton.target = self
        closeButton.action = #selector(closeWindow)
        closeButton.translatesAutoresizingMaskIntoConstraints = false
        closeButton.contentTintColor = .labelColor
        closeButton.wantsLayer = true
        self.closeButton = closeButton
        
        // Add buttons to container
        menuButtonsContainer.addSubview(deleteButton)
        menuButtonsContainer.addSubview(settingsButton)
        menuButtonsContainer.addSubview(closeButton)
        
        // Create container for search + scroll view
        let containerView = NSView()
        containerView.translatesAutoresizingMaskIntoConstraints = false
        containerView.addSubview(searchField)
        containerView.addSubview(menuButton)
        containerView.addSubview(menuButtonsContainer)
        containerView.addSubview(scrollView)
        
        // Add to host view
        hostView.subviews.forEach { $0.removeFromSuperview() }
        hostView.addSubview(containerView)
        
        // Enhanced spacing following Apple HIG 2025 guidelines
        let topPadding: CGFloat = 56 // Slightly more top padding for elegance
        let sidePadding: CGFloat = 12 // Increased side padding for better visual balance
        let searchHeight: CGFloat = 36 // Slightly taller for better touch targets
        let searchSpacing: CGFloat = 12 // More spacing between search and content
        let buttonSize: CGFloat = 32
        let buttonSpacing: CGFloat = 8
        
        // Store search field trailing constraint for animation
        searchFieldTrailingConstraint = searchField.trailingAnchor.constraint(equalTo: menuButton.leadingAnchor, constant: -buttonSpacing)
        
        NSLayoutConstraint.activate([
            // Container
            containerView.leadingAnchor.constraint(equalTo: hostView.leadingAnchor),
            containerView.trailingAnchor.constraint(equalTo: hostView.trailingAnchor),
            containerView.topAnchor.constraint(equalTo: hostView.topAnchor, constant: topPadding),
            containerView.bottomAnchor.constraint(equalTo: hostView.bottomAnchor),
            
            // Menu button (always visible)
            menuButton.trailingAnchor.constraint(equalTo: containerView.trailingAnchor, constant: -sidePadding),
            menuButton.topAnchor.constraint(equalTo: containerView.topAnchor),
            menuButton.widthAnchor.constraint(equalToConstant: buttonSize),
            menuButton.heightAnchor.constraint(equalToConstant: buttonSize),
            
            // Search field
            searchField.leadingAnchor.constraint(equalTo: containerView.leadingAnchor, constant: sidePadding),
            searchFieldTrailingConstraint!,
            searchField.topAnchor.constraint(equalTo: containerView.topAnchor),
            searchField.heightAnchor.constraint(equalToConstant: searchHeight),
            
            // Menu buttons container
            menuButtonsContainer.trailingAnchor.constraint(equalTo: containerView.trailingAnchor, constant: -sidePadding),
            menuButtonsContainer.topAnchor.constraint(equalTo: containerView.topAnchor),
            menuButtonsContainer.heightAnchor.constraint(equalToConstant: buttonSize),
            menuButtonsContainer.widthAnchor.constraint(equalToConstant: buttonSize * 3 + buttonSpacing * 2),
            
            // Delete button
            deleteButton.leadingAnchor.constraint(equalTo: menuButtonsContainer.leadingAnchor),
            deleteButton.centerYAnchor.constraint(equalTo: menuButtonsContainer.centerYAnchor),
            deleteButton.widthAnchor.constraint(equalToConstant: buttonSize),
            deleteButton.heightAnchor.constraint(equalToConstant: buttonSize),
            
            // Settings button
            settingsButton.leadingAnchor.constraint(equalTo: deleteButton.trailingAnchor, constant: buttonSpacing),
            settingsButton.centerYAnchor.constraint(equalTo: menuButtonsContainer.centerYAnchor),
            settingsButton.widthAnchor.constraint(equalToConstant: buttonSize),
            settingsButton.heightAnchor.constraint(equalToConstant: buttonSize),
            
            // Close button
            closeButton.leadingAnchor.constraint(equalTo: settingsButton.trailingAnchor, constant: buttonSpacing),
            closeButton.centerYAnchor.constraint(equalTo: menuButtonsContainer.centerYAnchor),
            closeButton.widthAnchor.constraint(equalToConstant: buttonSize),
            closeButton.heightAnchor.constraint(equalToConstant: buttonSize),
            
            // Scroll view
            scrollView.leadingAnchor.constraint(equalTo: containerView.leadingAnchor, constant: sidePadding),
            scrollView.trailingAnchor.constraint(equalTo: containerView.trailingAnchor, constant: -sidePadding),
            scrollView.topAnchor.constraint(equalTo: searchField.bottomAnchor, constant: searchSpacing),
            scrollView.bottomAnchor.constraint(equalTo: containerView.bottomAnchor)
        ])
        
        // Apply liquid glass styling to buttons after layout
        DispatchQueue.main.async { [weak self] in
            self?.applyLiquidGlassStyling()
        }
        
        // Build search index
        let allPinned = clipboardManager.getPinnedItems()
        let allUnpinned = clipboardManager.getUnpinnedHistory()
        searchEngine.buildIndex(from: allPinned + allUnpinned)
        
        tableView.reloadData()
        scrollToTop()
    }
    
    private func applyLiquidGlassStyling() {
        let buttonSize: CGFloat = 32
        let cornerRadius = buttonSize / 2
        
        // Style menu button (three-dots) with liquid glass bubble
        if let layer = menuButton?.layer {
            layer.cornerRadius = cornerRadius
            layer.backgroundColor = NSColor.white.withAlphaComponent(0.15).cgColor
            
            // Add border for glass effect
            layer.borderWidth = 0.5
            layer.borderColor = NSColor.white.withAlphaComponent(0.3).cgColor
            
            // Subtle shadow
            layer.shadowColor = NSColor.black.cgColor
            layer.shadowOpacity = 0.15
            layer.shadowOffset = CGSize(width: 0, height: 2)
            layer.shadowRadius = 6
            layer.masksToBounds = false
        }
        
        // Style individual menu buttons with liquid glass bubbles
        for button in [deleteButton, settingsButton, closeButton].compactMap({ $0 }) {
            if let layer = button.layer {
                layer.cornerRadius = cornerRadius
                layer.backgroundColor = NSColor.white.withAlphaComponent(0.15).cgColor
                
                // Add border for glass effect
                layer.borderWidth = 0.5
                layer.borderColor = NSColor.white.withAlphaComponent(0.3).cgColor
                
                // Subtle shadow
                layer.shadowColor = NSColor.black.cgColor
                layer.shadowOpacity = 0.15
                layer.shadowOffset = CGSize(width: 0, height: 2)
                layer.shadowRadius = 6
                layer.masksToBounds = false
            }
        }
    }
    
    @objc private func searchFieldChanged(_ sender: NSSearchField) {
        let query = sender.stringValue
        
        // Cancel previous search
        searchWorkItem?.cancel()
        
        // Debounce search for instant feel
        let workItem = DispatchWorkItem { [weak self] in
            self?.performSearch(query)
        }
        searchWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + searchEngine.debounceInterval, execute: workItem)
    }

    // MARK: - Scroll Detection for Infinite Scrolling
    
    @objc private func scrollViewDidScroll(_ notification: Notification) {
        guard self.scrollView != nil else { return }
        
        // Don't load more when searching or already loading
        guard searchQuery.isEmpty && !isLoadingMore else { return }
        
        // Cancel previous scroll check to prevent multiple simultaneous checks
        scrollCheckWorkItem?.cancel()
        
        // Check immediately but ensure we're using current state
        let workItem = DispatchWorkItem { [weak self] in
            guard let self = self else { return }
            guard let scrollView = self.scrollView,
                  let tableView = self.tableView else { return }
            
            // Double-check conditions (they might have changed)
            guard self.searchQuery.isEmpty && 
                  !self.isLoadingMore &&
                  self.displayedUnpinnedCount < self.totalUnpinnedCount else {
                return
            }
            
            // Use a more reliable method: check if last visible row is near the end
            let visibleRows = tableView.rows(in: scrollView.contentView.visibleRect)
            let lastVisibleRow = visibleRows.location + visibleRows.length - 1
            let totalRows = self.rows.count
            
            // If we're showing one of the last 5 rows, load more
            if lastVisibleRow >= totalRows - 5 {
                self.loadMoreItems()
            }
        }
        
        scrollCheckWorkItem = workItem
        // Use next run loop cycle to ensure we're checking after any pending updates
        DispatchQueue.main.async(execute: workItem)
    }
    
    // MARK: - NSTableView DataSource & Delegate
    
    func numberOfRows(in tableView: NSTableView) -> Int {
        return rows.count
    }
    
    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard row < rows.count else { return nil }
        
        let rowType = rows[row]
        
        switch rowType {
        case .sectionHeader(let title, let symbol):
            return createSectionHeaderView(title: title, systemSymbol: symbol)
        case .divider:
            return createDividerView()
        case .item(let item, let isPinned):
            return createItemCellView(for: item, isPinned: isPinned)
        case .emptyState:
            return createEmptyStateView()
        }
    }
    
    func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat {
        guard row < rows.count else { return 0 }
        
        let rowType = rows[row]
        
        switch rowType {
        case .sectionHeader:
            return 32
        case .divider:
            return 16
        case .item(let item, _):
            // Calculate height based on content
            switch item {
            case .text:
                return 60  // Approximate height for text items (adjusts based on content)
            case .image:
                return 170 // Height for image items
            case .url(_, let metadata):
                // URL with metadata (title/domain) needs more space
                return metadata?.title != nil ? 70 : 60
            case .file(_, _):
                return 70  // File items show name + path + metadata
            case .richText(_):
                return 60  // Rich text similar to plain text
            case .code(_, _):
                return 70  // Code items show language badge + code preview
            }
        case .emptyState:
            return 150
        }
    }
    
    func tableView(_ tableView: NSTableView, shouldSelectRow row: Int) -> Bool {
        return false  // We handle selection manually
    }
    
    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
        let rowView = NSTableRowView()
        rowView.isEmphasized = false
        return rowView
    }
    
    func tableView(_ tableView: NSTableView, didAdd rowView: NSTableRowView, forRow row: Int) {
        // When a row view is added/reused, reapply selection highlight if needed
        if row == selectedIndex {
            DispatchQueue.main.async { [weak self] in
                self?.applySelectionHighlight()
            }
        }
    }
    
    @objc private func handleDoubleClick(_ sender: NSTableView) {
        // Handle double-click - preview image if it's an image item
        let clickedRow = sender.clickedRow
        if clickedRow >= 0 && clickedRow < rows.count {
            previewImageIfSelected(at: clickedRow)
        }
    }
    
    // MARK: - Cell View Creators (delegated to factory)
    
    private func createSectionHeaderView(title: String, systemSymbol: String) -> NSView {
        return cellFactory.createSectionHeader(title: title, systemSymbol: systemSymbol)
    }
    
    private func createDividerView() -> NSView {
        return cellFactory.createDivider()
    }
    
    private func createEmptyStateView() -> NSView {
        return cellFactory.createEmptyState(isSearching: !searchQuery.isEmpty)
    }
    
    private func createItemCellView(for item: ClipboardItem, isPinned: Bool) -> NSView {
        return cellFactory.createItemCell(
            for: item,
            isPinned: isPinned,
            pinTag: pinTag(for: item),
            onCopy: #selector(copyItem(_:)),
            onPin: #selector(togglePin(_:))
        )
    }
    
    @objc private func deleteItem(_ sender: NSButton) {
        let tag = sender.tag
        let all = clipboardManager.getPinnedItems() + clipboardManager.getUnpinnedHistory()
        guard let item = all.first(where: { pinTag(for: $0) == tag }) else {
            Logger.log("Delete action: item not found for tag \(tag)", level: .error, category: Logger.clipboard)
            return
        }
        
        // Find the row index for this item
        if let index = rows.firstIndex(where: { 
            if case .item(let rowItem, _) = $0 {
                return rowItem == item
            }
            return false
        }) {
            deleteItemAtIndex(index)
        }
    }

    @objc private func closeOnFocusLoss() {
        Logger.log("Application lost focus, closing clipboard history", category: Logger.ui)
        self.window?.close()
        NotificationCenter.default.removeObserver(self, name: NSApplication.didResignActiveNotification, object: nil)
    }

    func showWindow() {
        Logger.log("Showing clipboard history window", category: Logger.ui)
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            
            // Reset to initial load count when showing window
            self.displayedUnpinnedCount = self.initialLoadCount
            
            // Clear search state
            self.searchQuery = ""
            self.filteredPinnedItems = []
            self.filteredUnpinnedItems = []
            
            self.setupUI()
            self.window?.makeKeyAndOrderFront(nil)
            
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                self.scrollToTop()
            }
        }

        NotificationCenter.default.removeObserver(
            self,
            name: NSApplication.didResignActiveNotification,
            object: nil
        )

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(closeOnFocusLoss),
            name: NSApplication.didResignActiveNotification,
            object: nil
        )
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { // Escape key code
            self.window?.close()
        } else {
            super.keyDown(with: event)
        }
    }
    
    // Suppress system beep sound only if user disabled feedback
    override func noResponder(for eventSelector: Selector) {
        // Only suppress if user explicitly disabled feedback
        if !UserDefaults.standard.bool(forKey: "DisableHapticFeedback") {
            super.noResponder(for: eventSelector)
        }
        // Otherwise do nothing (suppresses beep)
    }
    private func scrollToTop() {
        guard rows.count > 0 else { return }
        
        // Scroll to the first row
        // Use async to avoid layout recursion warnings
        DispatchQueue.main.async { [weak self] in
            guard let tableView = self?.tableView else { return }
            tableView.scrollRowToVisible(0)
        }
    }
    override func mouseEntered(with event: NSEvent) {
        if let userInfo = event.trackingArea?.userInfo {
            if let button = userInfo["button"] as? NSButton {
                NSCursor.pointingHand.push()
                // Enhanced hover effect with smooth animation
                NSAnimationContext.runAnimationGroup { context in
                    context.duration = 0.2
                    context.allowsImplicitAnimation = true
                button.contentTintColor = .controlAccentColor
                    // Subtle scale effect for modern Apple feel
                    button.layer?.transform = CATransform3DMakeScale(1.1, 1.1, 1.0)
                }
            } else if let container = userInfo["container"] as? NSView {
                let color = NSColor.selectedContentBackgroundColor.withAlphaComponent(0.1)
                NSAnimationContext.runAnimationGroup { context in
                    context.duration = 0.2
                    context.allowsImplicitAnimation = true
                container.layer?.backgroundColor = color.cgColor
                }
            }
        }
    }

    override func mouseExited(with event: NSEvent) {
        if let userInfo = event.trackingArea?.userInfo {
            if let button = userInfo["button"] as? NSButton {
                NSCursor.pop()
                // Smooth return to original state
                NSAnimationContext.runAnimationGroup { context in
                    context.duration = 0.2
                    context.allowsImplicitAnimation = true
                    button.contentTintColor = .secondaryLabelColor
                    button.layer?.transform = CATransform3DIdentity
                }
            } else if let container = userInfo["container"] as? NSView {
                NSAnimationContext.runAnimationGroup { context in
                    context.duration = 0.2
                    context.allowsImplicitAnimation = true
                container.layer?.backgroundColor = .clear
                }
            }
        }
    }

    // Add window delegate method to close when clicking outside
    func windowDidResignKey(_ notification: Notification) {
        if !isShowingAlert {
            Logger.log("Window lost focus, closing clipboard history", category: Logger.ui)
            self.window?.close()
        }
    }

    // MARK: - Toolbar Delegate
    
    func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier itemIdentifier: NSToolbarItem.Identifier, willBeInsertedIntoToolbar flag: Bool) -> NSToolbarItem? {
        return nil
    }
    
    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        return []
    }
    
    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        return []
    }
    
    @objc private func toggleMenu() {
        isMenuExpanded.toggle()
        
        let buttonSize: CGFloat = 32
        let buttonSpacing: CGFloat = 8
        let expandedWidth = buttonSize * 3 + buttonSpacing * 2
        
        if isMenuExpanded {
            // Expanding: buttons emerge with spring animation
            menuButtonsContainer?.isHidden = false
            
            // Set initial state for buttons (scaled down, transparent)
            for button in [deleteButton, settingsButton, closeButton].compactMap({ $0 }) {
                button.alphaValue = 0
                button.layer?.transform = CATransform3DMakeScale(0.5, 0.5, 1.0)
            }
            
            // Animate menu button fading out
            NSAnimationContext.runAnimationGroup({ context in
                context.duration = 0.25
                context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                self.menuButton?.animator().alphaValue = 0
            })
            
            // Animate each button emerging with staggered spring timing
            for (index, button) in [deleteButton, settingsButton, closeButton].compactMap({ $0 }).enumerated() {
                let delay = 0.1 + Double(index) * 0.06
                
                DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                    // Spring animation for scale
                    let scaleAnimation = CASpringAnimation(keyPath: "transform.scale")
                    scaleAnimation.fromValue = 0.5
                    scaleAnimation.toValue = 1.0
                    scaleAnimation.damping = 10.0
                    scaleAnimation.stiffness = 180.0
                    scaleAnimation.mass = 0.8
                    scaleAnimation.duration = scaleAnimation.settlingDuration
                    scaleAnimation.fillMode = .forwards
                    scaleAnimation.isRemovedOnCompletion = true
                    button.layer?.add(scaleAnimation, forKey: "scaleUp")
                    button.layer?.transform = CATransform3DIdentity
                    
                    // Fade in
                    NSAnimationContext.runAnimationGroup({ context in
                        context.duration = 0.3
                        context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                        button.animator().alphaValue = 1
                    })
                }
            }
            
            // Animate search field shrinking with spring morphing
            NSAnimationContext.runAnimationGroup({ context in
                context.duration = 0.6
                context.timingFunction = CAMediaTimingFunction(controlPoints: 0.34, 1.56, 0.64, 1.0)
                context.allowsImplicitAnimation = true
                self.searchFieldTrailingConstraint?.constant = -(expandedWidth + buttonSpacing)
                self.window?.contentView?.layoutSubtreeIfNeeded()
            })
            
            // Add a subtle scale pulse to the search bar as it shrinks
            if let searchLayer = self.searchField?.layer {
                let scaleAnim = CASpringAnimation(keyPath: "transform.scale.x")
                scaleAnim.fromValue = 1.0
                scaleAnim.toValue = 0.98
                scaleAnim.damping = 8.0
                scaleAnim.stiffness = 150.0
                scaleAnim.mass = 0.5
                scaleAnim.duration = scaleAnim.settlingDuration
                scaleAnim.autoreverses = true
                scaleAnim.fillMode = .forwards
                scaleAnim.isRemovedOnCompletion = true
                searchLayer.add(scaleAnim, forKey: "searchPulse")
            }
            
        } else {
            // Collapsing: buttons collapse with spring animation
            
            // Animate buttons collapsing (reverse stagger)
            for (index, button) in [deleteButton, settingsButton, closeButton].compactMap({ $0 }).enumerated().reversed() {
                let delay = Double(2 - index) * 0.05
                
                DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                    // Scale down animation
                    let scaleDown = CASpringAnimation(keyPath: "transform.scale")
                    scaleDown.fromValue = 1.0
                    scaleDown.toValue = 0.5
                    scaleDown.damping = 12.0
                    scaleDown.stiffness = 200.0
                    scaleDown.mass = 0.8
                    scaleDown.duration = scaleDown.settlingDuration
                    scaleDown.fillMode = .forwards
                    scaleDown.isRemovedOnCompletion = true
                    button.layer?.add(scaleDown, forKey: "scaleDown")
                    button.layer?.transform = CATransform3DMakeScale(0.5, 0.5, 1.0)
                    
                    // Fade out
                    NSAnimationContext.runAnimationGroup({ context in
                        context.duration = 0.2
                        context.timingFunction = CAMediaTimingFunction(name: .easeIn)
                        button.animator().alphaValue = 0
                    })
                }
            }
            
            // Animate menu button appearing with spring
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                self.menuButton?.layer?.transform = CATransform3DMakeScale(0.5, 0.5, 1.0)
                
                let scaleUp = CASpringAnimation(keyPath: "transform.scale")
                scaleUp.fromValue = 0.5
                scaleUp.toValue = 1.0
                scaleUp.damping = 10.0
                scaleUp.stiffness = 180.0
                scaleUp.mass = 0.8
                scaleUp.duration = scaleUp.settlingDuration
                scaleUp.fillMode = .forwards
                scaleUp.isRemovedOnCompletion = true
                self.menuButton?.layer?.add(scaleUp, forKey: "scaleUp")
                self.menuButton?.layer?.transform = CATransform3DIdentity
                
                NSAnimationContext.runAnimationGroup({ context in
                    context.duration = 0.3
                    context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                    self.menuButton?.animator().alphaValue = 1
                })
            }
            
            // Animate search field expanding with spring morphing
            NSAnimationContext.runAnimationGroup({ context in
                context.duration = 0.5
                context.timingFunction = CAMediaTimingFunction(controlPoints: 0.34, 1.56, 0.64, 1.0)
                context.allowsImplicitAnimation = true
                self.searchFieldTrailingConstraint?.constant = -buttonSpacing
                self.window?.contentView?.layoutSubtreeIfNeeded()
            })
            
            // Add a subtle scale pulse to the search bar as it expands
            if let searchLayer = self.searchField?.layer {
                let scaleAnim = CASpringAnimation(keyPath: "transform.scale.x")
                scaleAnim.fromValue = 0.98
                scaleAnim.toValue = 1.0
                scaleAnim.damping = 10.0
                scaleAnim.stiffness = 180.0
                scaleAnim.mass = 0.6
                scaleAnim.duration = scaleAnim.settlingDuration
                scaleAnim.fillMode = .forwards
                scaleAnim.isRemovedOnCompletion = true
                searchLayer.add(scaleAnim, forKey: "searchExpand")
            }
            
            // Clean up after animation
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                self.menuButtonsContainer?.isHidden = true
                
                // Clean up animations and restore state
                self.menuButton?.layer?.removeAllAnimations()
                self.menuButton?.alphaValue = 1
                self.menuButton?.layer?.transform = CATransform3DIdentity
                
                for button in [self.deleteButton, self.settingsButton, self.closeButton].compactMap({ $0 }) {
                    button.layer?.removeAllAnimations()
                    button.layer?.transform = CATransform3DIdentity
                }
            }
        }
        
        if !UserDefaults.standard.disableHapticFeedback {
            NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .default)
        }
    }
    
    @objc private func openSettings() {
        // Close the menu first
        if isMenuExpanded {
            toggleMenu()
        }
        
        // Open preferences window via AppDelegate
        if let appDelegate = NSApplication.shared.delegate as? AppDelegate {
            appDelegate.openSettings()
        }
        
        if !UserDefaults.standard.disableHapticFeedback {
            NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .default)
        }
    }
    
    @objc private func closeWindow() {
        // Close button should just collapse the menu
        if isMenuExpanded {
            toggleMenu()
        }
    }
    
    @objc private func clearHistory() {
        Logger.log("Showing clear history confirmation", category: Logger.ui)
        
        // Close the menu first
        if isMenuExpanded {
            toggleMenu()
        }
        
        let alert = NSAlert()
        alert.messageText = "Clear Clipboard History"
        alert.informativeText = "Are you sure you want to clear all clipboard history?"
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Clear")
        alert.addButton(withTitle: "Cancel")
        
        isShowingAlert = true
        
        alert.beginSheetModal(for: window!) { [weak self] response in
            guard let self = self else { return }
            
            self.isShowingAlert = false
            
            if response == .alertFirstButtonReturn {
                Logger.log("User confirmed clearing clipboard history", category: Logger.clipboard)
                self.clipboardManager.clearHistory()
                self.setupUI()
                if !UserDefaults.standard.disableHapticFeedback {
                NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .default)
                }
            } else {
                Logger.log("User cancelled clearing clipboard history", category: Logger.clipboard)
            }
        }
    }
}

// MARK: - Toolbar Item Identifiers
extension NSToolbarItem.Identifier {
    static let clearHistory = NSToolbarItem.Identifier("clearHistory")
}
