import Cocoa
import SwiftUI

class ClipboardWindowController: NSWindowController, NSWindowDelegate, NSToolbarDelegate, NSTableViewDataSource, NSTableViewDelegate, NSMenuDelegate {
    
    enum Layout {
        static let panelWidth: CGFloat = 320
        static let panelMinHeight: CGFloat = 240
        static let cellPadding: CGFloat = 14
        static let cellVerticalPadding: CGFloat = 7
        static let buttonSize: CGFloat = 28
        static let buttonSpacing: CGFloat = 6
        static let menuButtonSize: CGFloat = 32
        static let menuButtonSpacing: CGFloat = 8
        static let cornerRadius: CGFloat = 8
        static let initialLoadCount = 30
        static let loadMoreThreshold: CGFloat = 200
        static let batchSize = 20
    }
    
    let clipboardManager: ClipboardManager
    var tableView: NSTableView?
    var scrollView: NSScrollView?
    private let toolbarIdentifier = NSToolbar.Identifier("ClipboardToolbar")
    var isShowingAlert = false
    var isShowingEditSheet = false
    var editSheetData: (item: ClipboardItem, index: Int, textView: NSTextView)?
    var currentEditSheet: NSPanel?
    private var anchorMinXDuringResize: CGFloat?
    var selectedIndex: Int = -1
    
    // Virtual scrolling properties
    var displayedUnpinnedCount = Layout.initialLoadCount
    var allItems: [ClipboardItem] = []
    var pinnedItems: [ClipboardItem] = []
    var unpinnedItems: [ClipboardItem] = []
    var totalUnpinnedCount = 0
    var isLoadingMore = false
    var shouldSelectFirstAfterRefresh = false
    var scrollCheckWorkItem: DispatchWorkItem?
    
    // Search properties
    var searchField: NSSearchField?
    var searchQuery: String = ""
    var searchWorkItem: DispatchWorkItem?
    var filteredPinnedItems: [ClipboardItem] = []
    var filteredUnpinnedItems: [ClipboardItem] = []
    lazy var cellFactory: ClipboardCellFactory = ClipboardCellFactory(target: self)
    
    // Menu button properties
    var menuButton: NSButton?
    var deleteButton: NSButton?
    var settingsButton: NSButton?
    var closeButton: NSButton?
    var menuButtonsContainer: NSView?
    private var menuBackgroundView: NSVisualEffectView?
    private var menuBackgroundShapeLayer: CAShapeLayer?
    var isMenuExpanded = false
    var searchFieldTrailingConstraint: NSLayoutConstraint?
    
    // Paywall window
    private var paywallWindow: NSWindow?
    
    // Event monitors
    private var keyDownMonitor: Any?
    
    // Image hover preview
    private var imagePreviewPopover: NSPopover?
    private var imageHoverTimer: DispatchWorkItem?
    
    // Pin label editing
    var labelPopover: NSPopover?
    
    
    // Table structure: [Section Headers + Items]
    enum RowType {
        case sectionHeader(String, String)
        case divider
        case item(ClipboardItem, Bool, String?)
        case emptyState
    }
    var rows: [RowType] = []
    
    init(clipboardManager: ClipboardManager) {
        Logger.log("Initializing ClipboardWindowController", category: Logger.ui)
        self.clipboardManager = clipboardManager

        // Calculate full screen height
        let screenHeight = NSScreen.main?.visibleFrame.height ?? 800
        
        // Configure panel according to HIG
        let window = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: Layout.panelWidth, height: screenHeight),
            styleMask: [.titled, .closable, .resizable, .nonactivatingPanel, .fullSizeContentView, .unifiedTitleAndToolbar],
            backing: .buffered,
            defer: false
        )
        
        window.level = .floating
        window.title = "ClipShelf"
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        window.hidesOnDeactivate = false
        window.backgroundColor = .clear
        window.isOpaque = false
        // Lock width (320pt) but keep height resizable to full screen
        window.minSize = NSSize(width: Layout.panelWidth, height: Layout.panelMinHeight)
        window.maxSize = NSSize(width: Layout.panelWidth, height: CGFloat.greatestFiniteMagnitude)
        
        // Tahoe-style toolbar and titlebar configuration
        if #available(macOS 11.0, *) {
            window.titlebarSeparatorStyle = .none
            window.toolbarStyle = .unified
        }
        
        // Position the panel (center horizontally, align to screen vertically)
        if let screenFrame = NSScreen.main?.visibleFrame {
            let x = screenFrame.midX - window.frame.width/2
            let y = screenFrame.minY // Align to bottom of visible frame (full height)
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
        
        keyDownMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            return self?.handleKeyDown(event) ?? event
        }
        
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
        if let monitor = keyDownMonitor {
            NSEvent.removeMonitor(monitor)
        }
        if let scrollView = self.scrollView {
            NotificationCenter.default.removeObserver(self, name: NSView.boundsDidChangeNotification, object: scrollView.contentView)
        }
        NotificationCenter.default.removeObserver(self)
    }

    // MARK: - NSMenuDelegate
    
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        guard let tableView else { return }
        let clickedRow = tableView.clickedRow
        if let contextMenu = buildContextMenu(for: clickedRow) {
            for item in contextMenu.items {
                contextMenu.removeItem(item)
                menu.addItem(item)
            }
        }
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
            rebuildDataSource()
            tableView?.reloadData()
            
            // If we just copied something via keyboard, select the first item
            if shouldSelectFirstAfterRefresh {
                shouldSelectFirstAfterRefresh = false
                Task { @MainActor [weak self] in
                    self?.selectFirstItem()
                }
            } else {
                scrollToTop()
            }
        }
    }
    
    func selectFirstItem() {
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
                if foundRecentSection, case .item(_, let isPinned, _) = row, !isPinned {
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
    
    


    func findItem(byTag tag: Int) -> ClipboardItem? {
        // Check currently displayed rows first (covers search results from database)
        for row in rows {
            if case .item(let item, _, _) = row, pinTag(for: item) == tag {
                return item
            }
        }
        // Fallback to full in-memory lists
        let all = clipboardManager.getPinnedItems() + clipboardManager.getUnpinnedHistory()
        return all.first(where: { pinTag(for: $0) == tag })
    }

    func pinTag(for item: ClipboardItem) -> Int {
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

    @objc func togglePin(_ sender: NSButton) {
        let tag = sender.tag
        guard let match = findItem(byTag: tag) else { return }
        
        let wasPinned = clipboardManager.isPinned(match)
        
        clipboardManager.togglePin(match) { [weak self] in
            guard let self else { return }
            self.rebuildDataSource()
            self.tableView?.reloadData()
            self.scrollToTop()
        }
        
        // Immediate visual feedback on the button
        sender.wantsLayer = true
        let originalColor = sender.contentTintColor
        sender.image = NSImage(systemSymbolName: wasPinned ? "pin" : "pin.slash", accessibilityDescription: wasPinned ? "Pin" : "Unpin")
        
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.2
            context.timingFunction = CAMediaTimingFunction(controlPoints: 0.25, 0.1, 0.25, 1.0)
            context.allowsImplicitAnimation = true
            sender.contentTintColor = wasPinned ? .secondaryLabelColor : .systemBlue
            sender.layer?.transform = CATransform3DMakeScale(1.05, 1.05, 1.0)
        }, completionHandler: {
            NSAnimationContext.runAnimationGroup({ context in
                context.duration = 0.15
                context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                context.allowsImplicitAnimation = true
                sender.layer?.transform = CATransform3DIdentity
            }, completionHandler: {
                Task { @MainActor in
                    try? await Task.sleep(for: .seconds(0.4))
                    await NSAnimationContext.runAnimationGroup({ context in
                        context.duration = 0.2
                        context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                        context.allowsImplicitAnimation = true
                        sender.contentTintColor = originalColor
                    })
                }
            })
        })
    }

    private func showImagePreviewPopover(for imageData: Data, relativeTo view: NSView) {
        guard view.window != nil, let image = NSImage(data: imageData) else { return }
        
        imagePreviewPopover?.performClose(nil)
        
        let maxPreviewSize: CGFloat = 480
        let aspect = image.size.width / max(image.size.height, 1)
        let previewWidth = min(image.size.width, maxPreviewSize)
        let previewHeight = previewWidth / aspect
        
        let imageView = NSImageView(image: image)
        imageView.imageScaling = .scaleProportionallyDown
        
        let viewController = NSViewController()
        viewController.view = imageView
        viewController.preferredContentSize = NSSize(width: previewWidth, height: min(previewHeight, maxPreviewSize))
        
        let popover = NSPopover()
        popover.contentViewController = viewController
        popover.behavior = .semitransient
        popover.animates = !prefersReducedMotion
        popover.show(relativeTo: view.bounds, of: view, preferredEdge: .maxX)
        
        imagePreviewPopover = popover
    }
    
    func clearSelection() {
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
    
    func setSelection(_ index: Int) {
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
        NotificationCenter.default.post(name: .onboardingDidNavigateClipboard, object: nil)
        
        // Highlight new selection
        if selectedIndex >= 0 && selectedIndex < rows.count {
            // Scroll to make it visible
            tableView.scrollRowToVisible(selectedIndex)
            
            // Apply highlight asynchronously to avoid layout recursion
            Task { @MainActor [weak self] in
                self?.applySelectionHighlight()
            }
            
            // Keep window as first responder to maintain keyboard control
            window?.makeFirstResponder(window?.contentView)
        }
    }
    
    func applySelectionHighlight() {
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
    
    @objc func copyItem(_ sender: NSButton) {
        let tag = sender.tag
        guard let item = findItem(byTag: tag) else {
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
            sender.wantsLayer = true
            sender.image = NSImage(systemSymbolName: "checkmark.circle.fill", accessibilityDescription: "Copied")
            sender.contentTintColor = .systemGreen
            
            if prefersReducedMotion {
                Task { @MainActor in
                    try? await Task.sleep(for: .seconds(0.6))
                    sender.image = originalImage
                    sender.contentTintColor = .secondaryLabelColor
                }
            } else {
                NSAnimationContext.runAnimationGroup({ context in
                    context.duration = 0.2
                    context.timingFunction = CAMediaTimingFunction(controlPoints: 0.25, 0.1, 0.25, 1.0)
                    context.allowsImplicitAnimation = true
                    sender.layer?.transform = CATransform3DMakeScale(1.05, 1.05, 1.0)
                }, completionHandler: {
                    NSAnimationContext.runAnimationGroup({ context in
                        context.duration = 0.15
                        context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                        context.allowsImplicitAnimation = true
                        sender.layer?.transform = CATransform3DIdentity
                    })
                })
                
                Task { @MainActor in
                    try? await Task.sleep(for: .seconds(0.6))
                    await NSAnimationContext.runAnimationGroup({ context in
                        context.duration = 0.2
                        context.allowsImplicitAnimation = true
                        sender.image = originalImage
                        sender.contentTintColor = .secondaryLabelColor
                    })
                }
            }
        }
        
        Logger.log("Item copied successfully", category: Logger.clipboard)
        NotificationCenter.default.post(name: .clipboardItemCopiedFromClipShelf, object: nil)
        
        // Close window if setting is enabled (smooth close after animation starts)
        if UserDefaults.standard.closeAppOnCopy {
            // Small delay to let the copy animation start, then close smoothly
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(0.15))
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
        // Set up double-click action for editing/preview
        tableView.target = self
        tableView.doubleAction = #selector(handleDoubleClick(_:))
        Logger.log("Set up table view with double-click action", category: Logger.ui)
        
        // Add single column (accounting for side padding: 320 - 20)
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("ClipboardColumn"))
        column.width = 300
        column.resizingMask = [] // Prevent column resizing
        tableView.addTableColumn(column)
        
        let contextMenu = NSMenu()
        contextMenu.delegate = self
        tableView.menu = contextMenu
        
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
        
        // No background view needed - keep buttons clean and modern
        self.menuBackgroundView = nil
        self.menuBackgroundShapeLayer = nil
        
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
        containerView.addSubview(scrollView)
        containerView.addSubview(menuButton)
        containerView.addSubview(menuButtonsContainer)
        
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
        Task { @MainActor [weak self] in
            self?.applyLiquidGlassStyling()
        }
        
        // Initial data load (database search doesn't need index building)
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
    
    @objc func editLabelFromButton(_ sender: NSButton) {
        let tag = sender.tag
        guard let index = rows.firstIndex(where: {
            if case .item(let item, _, _) = $0 {
                return pinTag(for: item) == tag
            }
            return false
        }) else { return }
        editPinLabel(at: index)
    }
    
    @objc private func deleteItem(_ sender: NSButton) {
        let tag = sender.tag
        guard let item = findItem(byTag: tag) else {
            Logger.log("Delete action: item not found for tag \(tag)", level: .error, category: Logger.clipboard)
            return
        }
        
        // Find the row index for this item
        if let index = rows.firstIndex(where: { 
            if case .item(let rowItem, _, _) = $0 {
                return rowItem == item
            }
            return false
        }) {
            deleteItemAtIndex(index)
        }
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        // Prevent window from closing if we have an attached sheet or modal
        if sender.attachedSheet != nil {
            Logger.log("windowShouldClose: preventing close - has attached sheet", category: Logger.ui)
            return false
        }
        
        if isShowingEditSheet || isShowingAlert {
            Logger.log("windowShouldClose: preventing close - modal flag set (edit: \(isShowingEditSheet), alert: \(isShowingAlert))", category: Logger.ui)
            return false
        }
        
        Logger.log("windowShouldClose: allowing close", category: Logger.ui)
        return true
    }
    
    @objc func closeOnFocusLoss() {
        // Check if window has an attached sheet - this is the most reliable check
        if let window = self.window, window.attachedSheet != nil {
            Logger.log("closeOnFocusLoss called but window has attached sheet - ignoring", category: Logger.ui)
            return
        }
        
        // Double-check flags as a safety net
        if isShowingEditSheet || isShowingAlert {
            Logger.log("closeOnFocusLoss called but modal flag is set - ignoring (edit: \(isShowingEditSheet), alert: \(isShowingAlert))", category: Logger.ui)
            return
        }
        
        Logger.log("Application lost focus, closing clipboard history", category: Logger.ui)
        imagePreviewPopover?.performClose(nil)
        imagePreviewPopover = nil
        labelPopover?.performClose(nil)
        labelPopover = nil
        self.window?.close()
        NotificationCenter.default.removeObserver(self, name: NSApplication.didResignActiveNotification, object: nil)
    }

    func showWindow() {
        Logger.log("Showing clipboard history window", category: Logger.ui)
        
        // Check if trial has expired and paywall should be shown
        if TrialManager.shared.shouldShowPaywall() {
            Logger.log("Trial expired - showing paywall instead", category: Logger.ui)
            showPaywallWindow()
            return
        }
        
        Task { @MainActor [weak self] in
            guard let self = self else { return }
            
            // If window is already visible and has an edit sheet, just bring it to front
            if self.window?.isVisible == true && (self.isShowingEditSheet || self.isShowingAlert) {
                Logger.log("Window already visible with modal - just bringing to front", category: Logger.ui)
                self.window?.makeKeyAndOrderFront(nil)
                return
            }
            
            // Reset to initial load count when showing window
            self.displayedUnpinnedCount = Layout.initialLoadCount
            
            // Clear search state
            self.searchQuery = ""
            self.filteredPinnedItems = []
            self.filteredUnpinnedItems = []
            
            self.setupUI()
            self.window?.makeKeyAndOrderFront(nil)
            
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(0.05))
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
    func scrollToTop() {
        guard rows.count > 0 else { return }
        
        // Scroll to the first row
        // Use async to avoid layout recursion warnings
        Task { @MainActor [weak self] in
            guard let tableView = self?.tableView else { return }
            tableView.scrollRowToVisible(0)
        }
    }
    override func mouseEntered(with event: NSEvent) {
        guard let userInfo = event.trackingArea?.userInfo else { return }
        
        if let button = userInfo["button"] as? NSButton {
            NSCursor.pointingHand.push()
            if prefersReducedMotion {
                button.contentTintColor = .controlAccentColor
            } else {
                NSAnimationContext.runAnimationGroup { context in
                    context.duration = 0.2
                    context.allowsImplicitAnimation = true
                    button.contentTintColor = .controlAccentColor
                    button.layer?.transform = CATransform3DMakeScale(1.1, 1.1, 1.0)
                }
            }
        } else if let imageView = userInfo["imageView"] as? NSImageView,
                  let imageData = userInfo["imageData"] as? Data {
            imageHoverTimer?.cancel()
            let work = DispatchWorkItem { [weak self] in
                self?.showImagePreviewPopover(for: imageData, relativeTo: imageView)
            }
            imageHoverTimer = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: work)
        } else if let container = userInfo["container"] as? NSView {
            let color = NSColor.selectedContentBackgroundColor.withAlphaComponent(0.1)
            if prefersReducedMotion {
                container.layer?.backgroundColor = color.cgColor
            } else {
                NSAnimationContext.runAnimationGroup { context in
                    context.duration = 0.2
                    context.allowsImplicitAnimation = true
                    container.layer?.backgroundColor = color.cgColor
                }
            }
        }
    }

    override func mouseExited(with event: NSEvent) {
        guard let userInfo = event.trackingArea?.userInfo else { return }
        
        if let button = userInfo["button"] as? NSButton {
            NSCursor.pop()
            if prefersReducedMotion {
                button.contentTintColor = .secondaryLabelColor
                button.layer?.transform = CATransform3DIdentity
            } else {
                NSAnimationContext.runAnimationGroup { context in
                    context.duration = 0.2
                    context.allowsImplicitAnimation = true
                    button.contentTintColor = .secondaryLabelColor
                    button.layer?.transform = CATransform3DIdentity
                }
            }
        } else if userInfo["imageView"] != nil {
            imageHoverTimer?.cancel()
            imageHoverTimer = nil
            imagePreviewPopover?.performClose(nil)
            imagePreviewPopover = nil
        } else if let container = userInfo["container"] as? NSView {
            if prefersReducedMotion {
                container.layer?.backgroundColor = .clear
            } else {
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
        // Don't close if we have an attached sheet
        if let window = self.window, window.attachedSheet != nil {
            Logger.log("windowDidResignKey: window has attached sheet - not closing", category: Logger.ui)
            return
        }
        
        // Don't close if showing alert or edit sheet
        if isShowingAlert || isShowingEditSheet {
            Logger.log("windowDidResignKey: modal is open (alert: \(isShowingAlert), edit: \(isShowingEditSheet)) - not closing", category: Logger.ui)
            return
        }
        
        Logger.log("Window lost focus, closing clipboard history", category: Logger.ui)
        self.window?.close()
    }

    var prefersReducedMotion: Bool {
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }
    
    // MARK: - Paywall
    
    private func showPaywallWindow() {
        // If paywall is already showing, just bring it to front
        if let existingPaywall = paywallWindow, existingPaywall.isVisible {
            Logger.log("Paywall already visible, bringing to front", category: Logger.ui)
            NSApp.activate(ignoringOtherApps: true)
            existingPaywall.makeKeyAndOrderFront(nil)
            existingPaywall.orderFrontRegardless()
            return
        }
        
        Logger.log("Creating paywall window", category: Logger.ui)
        
        let paywallVC: NSViewController
        if #available(macOS 12.0, *) {
            paywallVC = NSHostingController(rootView: PaywallView())
        } else {
            paywallVC = PaywallViewController()
        }
        
        // Create panel for paywall (panels are better for floating windows)
        let newPaywallWindow = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 500, height: 700),
            styleMask: [.titled, .closable, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        newPaywallWindow.title = "Unlock ClipShelf"
        newPaywallWindow.contentViewController = paywallVC
        newPaywallWindow.isReleasedWhenClosed = false
        newPaywallWindow.hidesOnDeactivate = false
        newPaywallWindow.isFloatingPanel = true
        newPaywallWindow.becomesKeyOnlyIfNeeded = false
        
        // Set delegate to clean up when closed
        newPaywallWindow.delegate = self
        
        // Store strong reference BEFORE showing
        paywallWindow = newPaywallWindow
        
        // Center and show
        newPaywallWindow.center()
        
        Logger.log("Activating app and showing paywall window", category: Logger.ui)
        
        // Activate app first
        NSApp.activate(ignoringOtherApps: true)
        
        // Show window with maximum visibility
        newPaywallWindow.level = .floating
        newPaywallWindow.makeKeyAndOrderFront(nil)
        newPaywallWindow.orderFrontRegardless()
        
        // Force it to be key window
        Task { @MainActor in
            newPaywallWindow.makeKey()
            Logger.log("Paywall window frame: \(newPaywallWindow.frame)", category: Logger.ui)
            Logger.log("Paywall window isVisible: \(newPaywallWindow.isVisible)", category: Logger.ui)
            Logger.log("Paywall window isKeyWindow: \(newPaywallWindow.isKeyWindow)", category: Logger.ui)
        }
        
        Logger.log("Paywall window displayed", category: Logger.ui)
    }
    
    // Clean up paywall window when it closes
    func windowWillClose(_ notification: Notification) {
        if let closingWindow = notification.object as? NSWindow, closingWindow == paywallWindow {
            Logger.log("Paywall window closing, cleaning up", category: Logger.ui)
            paywallWindow = nil
        }
    }
    
}

// MARK: - Toolbar Item Identifiers
extension NSToolbarItem.Identifier {
    static let clearHistory = NSToolbarItem.Identifier("clearHistory")
}

