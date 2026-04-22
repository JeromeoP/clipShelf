import Cocoa

extension ClipboardWindowController {

    // MARK: - Data Source Management

    func rebuildDataSource() {
        let allPinned = clipboardManager.getPinnedItems()
        let allUnpinned = clipboardManager.getUnpinnedHistory()
        
        if searchQuery.isEmpty {
            pinnedItems = allPinned
            unpinnedItems = Array(allUnpinned.prefix(displayedUnpinnedCount))
            totalUnpinnedCount = clipboardManager.getTotalUnpinnedCount()
        } else {
            pinnedItems = filteredPinnedItems
            unpinnedItems = filteredUnpinnedItems
            totalUnpinnedCount = filteredUnpinnedItems.count
        }
        
        allItems = pinnedItems + unpinnedItems
        
        rows.removeAll()
        
        
        if pinnedItems.isEmpty && unpinnedItems.isEmpty {
            rows.append(.emptyState)
            return
        }
        
        if searchQuery.isEmpty {
            let collections = clipboardManager.getCollections()
            let activeCollection = clipboardManager.getActiveCollection()
            
            if !pinnedItems.isEmpty || collections.count > 1 {
                rows.append(.sectionHeader(activeCollection.name, "pin"))
                for item in pinnedItems {
                    rows.append(.item(item, true, clipboardManager.getPinLabel(for: item)))
                }
                if pinnedItems.isEmpty {
                    rows.append(.emptyState)
                }
                rows.append(.divider)
            }
            
            if !unpinnedItems.isEmpty {
                rows.append(.sectionHeader("Recent", "clock.arrow.circlepath"))
                for item in unpinnedItems {
                    rows.append(.item(item, false, nil))
                }
            } else if !pinnedItems.isEmpty {
                rows.append(.sectionHeader("Recent", "clock.arrow.circlepath"))
                rows.append(.emptyState)
            }
        } else {
            rows.append(.sectionHeader("Results", "magnifyingglass"))
            for item in unpinnedItems {
                let isPinned = clipboardManager.isPinned(item)
                rows.append(.item(item, isPinned, isPinned ? clipboardManager.getPinLabel(for: item) : nil))
            }
        }
    }

    func loadMoreItems() {
        guard !isLoadingMore else { return }
        guard displayedUnpinnedCount < totalUnpinnedCount else { return }
        
        isLoadingMore = true
        
        let currentlySelectedIndex = selectedIndex
        var currentlySelectedItem: ClipboardItem?
        if currentlySelectedIndex >= 0 && currentlySelectedIndex < rows.count,
           case .item(let item, _, _) = rows[currentlySelectedIndex] {
            currentlySelectedItem = item
        }
        
        let remainingItems = totalUnpinnedCount - displayedUnpinnedCount
        let itemsToLoad = min(Layout.batchSize, remainingItems)
        
        let oldRowCount = rows.count
        
        let currentInMemoryCount = clipboardManager.getUnpinnedHistory().count
        if displayedUnpinnedCount + itemsToLoad > currentInMemoryCount {
            let neededFromDB = (displayedUnpinnedCount + itemsToLoad) - currentInMemoryCount
            Logger.log("Loading \(neededFromDB) more items from database into memory", category: Logger.ui)
            _ = clipboardManager.loadMoreItemsFromDatabase(batchSize: max(neededFromDB, 250))
        }
        
        displayedUnpinnedCount += itemsToLoad
        
        let allUnpinned = clipboardManager.getUnpinnedHistory()
        unpinnedItems = Array(allUnpinned.prefix(displayedUnpinnedCount))
        allItems = pinnedItems + unpinnedItems
        
        rebuildDataSource()
        
        let newRowCount = rows.count
        let rowsAdded = newRowCount - oldRowCount
        
        if rowsAdded > 0 {
            tableView?.reloadData()
            
            if let selectedItem = currentlySelectedItem {
                Task { @MainActor [weak self] in
                    guard let self = self else { return }
                    for (index, row) in self.rows.enumerated() {
                        if case .item(let item, _, _) = row, item == selectedItem {
                            self.selectedIndex = index
                            self.applySelectionHighlight()
                            break
                        }
                    }
                }
            }
        } else {
            tableView?.reloadData()
        }
        
        isLoadingMore = false
        
        Logger.log("Loaded \(itemsToLoad) more items, now showing \(displayedUnpinnedCount)/\(totalUnpinnedCount)", category: Logger.ui)
    }

    // MARK: - Scroll Detection

    @objc func scrollViewDidScroll(_ notification: Notification) {
        guard self.scrollView != nil else { return }
        
        guard searchQuery.isEmpty && !isLoadingMore else { return }
        
        scrollCheckWorkItem?.cancel()
        
        let workItem = DispatchWorkItem { [weak self] in
            guard let self = self else { return }
            guard let scrollView = self.scrollView,
                  let tableView = self.tableView else { return }
            
            guard self.searchQuery.isEmpty && 
                  !self.isLoadingMore &&
                  self.displayedUnpinnedCount < self.totalUnpinnedCount else {
                return
            }
            
            let visibleRows = tableView.rows(in: scrollView.contentView.visibleRect)
            let lastVisibleRow = visibleRows.location + visibleRows.length - 1
            let totalRows = self.rows.count
            
            if lastVisibleRow >= totalRows - 5 {
                self.loadMoreItems()
            }
        }
        
        scrollCheckWorkItem = workItem
        DispatchQueue.main.async(execute: workItem)
    }

    // MARK: - NSTableViewDataSource

    func numberOfRows(in tableView: NSTableView) -> Int {
        return rows.count
    }

    // MARK: - NSTableViewDelegate

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard row < rows.count else { return nil }
        
        let rowType = rows[row]
        
        switch rowType {
        case .sectionHeader(let title, let symbol):
            return createSectionHeaderView(title: title, systemSymbol: symbol)
        case .divider:
            return createDividerView()
        case .item(let item, let isPinned, let pinLabel):
            return createItemCellView(for: item, isPinned: isPinned, pinLabel: pinLabel)
        case .emptyState:
            return createEmptyStateView()
        }
    }

    func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat {
        guard row < rows.count else { return 0 }
        
        let rowType = rows[row]
        
        switch rowType {
        case .sectionHeader(_, let symbol):
            if symbol == "pin" && clipboardManager.getCollections().count > 1 {
                return 32
            }
            return 26
        case .divider:
            return 10
        case .item(let item, let isPinned, let pinLabel):
            let labelHeight: CGFloat = (isPinned && pinLabel != nil) ? 16 : 0
            switch item {
            case .text:
                return 48 + labelHeight
            case .image(let imageData):
                return Self.imageRowHeight(for: imageData) + labelHeight
            case .url(_, let metadata):
                return (metadata?.title != nil ? 58 : 48) + labelHeight
            case .file:
                return 56 + labelHeight
            case .richText:
                return 48 + labelHeight
            case .code:
                return 58 + labelHeight
            }
        case .emptyState:
            return 150
        }
    }

    private static func imageRowHeight(for imageData: Data) -> CGFloat {
        let padding: CGFloat = 14
        let maxHeight: CGFloat = 120
        let minHeight: CGFloat = 50
        let availableWidth = Layout.panelWidth - (padding * 2) - 72
        
        guard let image = NSImage(data: imageData), image.size.height > 0 else {
            return minHeight
        }
        
        let aspect = image.size.width / image.size.height
        let fittedHeight = availableWidth / aspect + padding
        return min(max(fittedHeight, minHeight), maxHeight)
    }

    func tableView(_ tableView: NSTableView, shouldSelectRow row: Int) -> Bool {
        return false
    }

    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
        let rowView = NSTableRowView()
        rowView.isEmphasized = false
        return rowView
    }

    func tableView(_ tableView: NSTableView, didAdd rowView: NSTableRowView, forRow row: Int) {
        if row == selectedIndex {
            Task { @MainActor [weak self] in
                self?.applySelectionHighlight()
            }
        }
    }

    // MARK: - Double Click Handling

    @objc func handleDoubleClick(_ sender: NSTableView) {
        let clickedRow = sender.clickedRow
        Logger.log("Double-click detected on row \(clickedRow), total rows: \(rows.count)", category: Logger.ui)
        
        if clickedRow >= 0 && clickedRow < rows.count {
            guard case .item(let item, _, _) = rows[clickedRow] else {
                Logger.log("Double-clicked row is not an item (header/divider/empty)", category: Logger.ui)
                return
            }
            
            if case .image = item {
                Logger.log("Double-clicked image, showing preview", category: Logger.ui)
                previewImageIfSelected(at: clickedRow)
            } else {
                Logger.log("Double-clicked editable item, opening edit dialog", category: Logger.ui)
                editItemAtIndex(clickedRow)
            }
        } else {
            Logger.log("Double-click outside valid row range", category: Logger.ui)
        }
    }

    @objc func handleCellDoubleClick(_ sender: NSClickGestureRecognizer) {
        Logger.log("Cell double-click gesture detected", category: Logger.ui)
        
        guard let view = sender.view,
              let pinTagNumber = objc_getAssociatedObject(view, "pinTag") as? NSNumber else {
            Logger.log("Could not retrieve pinTag from gesture recognizer view", level: .error, category: Logger.ui)
            return
        }
        let pinTag = pinTagNumber.intValue
        
        guard let item = findItem(byTag: pinTag) else {
            Logger.log("Could not find item for pinTag \(pinTag)", level: .error, category: Logger.ui)
            return
        }
        
        guard let index = rows.firstIndex(where: {
            if case .item(let rowItem, _, _) = $0 {
                return rowItem == item
            }
            return false
        }) else {
            Logger.log("Could not find row index for item", level: .error, category: Logger.ui)
            return
        }
        
        Logger.log("Cell double-click on item at index \(index)", category: Logger.ui)
        
        if case .image = item {
            Logger.log("Double-clicked image cell, showing preview", category: Logger.ui)
            previewImageIfSelected(at: index)
        } else {
            Logger.log("Double-clicked editable cell, opening edit dialog", category: Logger.ui)
            editItemAtIndex(index)
        }
    }

    // MARK: - Context Menu
    
    func buildContextMenu(for row: Int) -> NSMenu? {
        guard row >= 0, row < rows.count,
              case .item(let item, let isPinned, _) = rows[row] else { return nil }
        
        let menu = NSMenu()
        let collections = clipboardManager.getCollections()
        
        if isPinned && collections.count > 1 {
            let moveMenu = NSMenu()
            for collection in collections where collection.id != clipboardManager.activeCollectionId {
                let moveItem = NSMenuItem(title: collection.name, action: #selector(moveToCollectionFromMenu(_:)), keyEquivalent: "")
                moveItem.target = self
                moveItem.representedObject = (item, collection.id)
                moveMenu.addItem(moveItem)
            }
            let moveMenuItem = NSMenuItem(title: "Move to...", action: nil, keyEquivalent: "")
            moveMenuItem.submenu = moveMenu
            menu.addItem(moveMenuItem)
        }
        
        if isPinned {
            let activeCollection = clipboardManager.getActiveCollection()
            if activeCollection.id != "pinned" {
                menu.addItem(NSMenuItem.separator())
                
                let renameItem = NSMenuItem(title: "Rename \"\(activeCollection.name)\"...", action: #selector(renameActiveCollection(_:)), keyEquivalent: "")
                renameItem.target = self
                menu.addItem(renameItem)
                
                let deleteItem = NSMenuItem(title: "Delete \"\(activeCollection.name)\"", action: #selector(deleteActiveCollection(_:)), keyEquivalent: "")
                deleteItem.target = self
                menu.addItem(deleteItem)
            }
        }
        
        guard menu.items.count > 0 else { return nil }
        return menu
    }
    
    @objc func moveToCollectionFromMenu(_ sender: NSMenuItem) {
        guard let (item, collectionId) = sender.representedObject as? (ClipboardItem, String) else { return }
        clipboardManager.moveItemToCollection(item, collectionId: collectionId)
    }
    
    @objc func renameActiveCollection(_ sender: NSMenuItem) {
        let activeCollection = clipboardManager.getActiveCollection()
        guard activeCollection.id != "pinned" else { return }
        
        let alert = NSAlert()
        alert.messageText = "Rename Collection"
        alert.informativeText = "Enter a new name:"
        alert.alertStyle = .informational
        alert.addButton(withTitle: "Rename")
        alert.addButton(withTitle: "Cancel")
        
        let textField = NSTextField(frame: NSRect(x: 0, y: 0, width: 200, height: 24))
        textField.stringValue = activeCollection.name
        alert.accessoryView = textField
        
        guard let window = self.window else { return }
        
        alert.beginSheetModal(for: window) { [weak self] response in
            guard response == .alertFirstButtonReturn else { return }
            let name = textField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            if !name.isEmpty {
                self?.clipboardManager.renameCollection(id: activeCollection.id, name: name)
            }
        }
    }
    
    @objc func deleteActiveCollection(_ sender: NSMenuItem) {
        let activeCollection = clipboardManager.getActiveCollection()
        guard activeCollection.id != "pinned" else { return }
        
        let alert = NSAlert()
        alert.messageText = "Delete \"\(activeCollection.name)\"?"
        alert.informativeText = "Items in this collection will be unpinned and moved back to Recent."
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Delete")
        alert.addButton(withTitle: "Cancel")
        
        guard let window = self.window else { return }
        
        alert.beginSheetModal(for: window) { [weak self] response in
            guard response == .alertFirstButtonReturn else { return }
            self?.clipboardManager.deleteCollection(id: activeCollection.id)
        }
    }
    
    // MARK: - Cell View Creators

    private func createSectionHeaderView(title: String, systemSymbol: String) -> NSView {
        let collections = clipboardManager.getCollections()
        
        if systemSymbol == "pin" && collections.count > 1 {
            return createCollectionPickerHeader(collections: collections)
        }
        
        let header = cellFactory.createSectionHeader(title: title, systemSymbol: systemSymbol)
        
        if systemSymbol == "pin" && collections.count < ClipboardDatabase.maxCollections {
            addCollectionButton(to: header)
        }
        
        return header
    }
    
    private func createCollectionPickerHeader(collections: [PinnedCollection]) -> NSView {
        let container = NSView()
        container.wantsLayer = true
        
        let activeCollection = clipboardManager.getActiveCollection()
        
        let pill = NSButton(title: "\(activeCollection.name) ▾", target: self, action: #selector(showCollectionPopup(_:)))
        pill.bezelStyle = .recessed
        pill.isBordered = true
        pill.controlSize = .small
        pill.font = .systemFont(ofSize: AppDesign.Font.caption, weight: .semibold)
        pill.contentTintColor = .controlAccentColor
        pill.translatesAutoresizingMaskIntoConstraints = false
        pill.lineBreakMode = .byTruncatingTail
        container.addSubview(pill)
        
        NSLayoutConstraint.activate([
            pill.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: AppDesign.Spacing.md),
            pill.centerYAnchor.constraint(equalTo: container.centerYAnchor),
            pill.widthAnchor.constraint(lessThanOrEqualToConstant: 200),
        ])
        
        return container
    }
    
    @objc func showCollectionPopup(_ sender: NSButton) {
        let collections = clipboardManager.getCollections()
        let activeId = clipboardManager.activeCollectionId
        
        let menu = NSMenu()
        
        for collection in collections {
            let item = NSMenuItem(title: collection.name, action: #selector(switchCollection(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = collection.id
            if collection.id == activeId {
                item.state = .on
            }
            menu.addItem(item)
        }
        
        menu.addItem(NSMenuItem.separator())
        
        if collections.count < ClipboardDatabase.maxCollections {
            let addItem = NSMenuItem(title: "New Collection...", action: #selector(addCollectionClicked(_:)), keyEquivalent: "")
            addItem.target = self
            menu.addItem(addItem)
        }
        
        let activeCollection = clipboardManager.getActiveCollection()
        if activeCollection.id != "pinned" {
            menu.addItem(NSMenuItem.separator())
            
            let renameItem = NSMenuItem(title: "Rename \"\(activeCollection.name)\"...", action: #selector(renameActiveCollection(_:)), keyEquivalent: "")
            renameItem.target = self
            menu.addItem(renameItem)
            
            let deleteItem = NSMenuItem(title: "Delete \"\(activeCollection.name)\"", action: #selector(deleteActiveCollection(_:)), keyEquivalent: "")
            deleteItem.target = self
            menu.addItem(deleteItem)
        }
        
        let location = NSPoint(x: 0, y: sender.bounds.minY)
        menu.popUp(positioning: nil, at: location, in: sender)
    }
    
    @objc func switchCollection(_ sender: NSMenuItem) {
        guard let collectionId = sender.representedObject as? String else { return }
        clipboardManager.setActiveCollection(id: collectionId)
        
        if !UserDefaults.standard.disableHapticFeedback {
            NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .default)
        }
    }
    
    private func addCollectionButton(to header: NSView) {
        let addButton = NSButton(image: NSImage(systemSymbolName: "plus.circle", accessibilityDescription: "Add collection")!, target: self, action: #selector(addCollectionClicked(_:)))
        addButton.bezelStyle = .recessed
        addButton.isBordered = false
        addButton.translatesAutoresizingMaskIntoConstraints = false
        addButton.controlSize = .small
        header.addSubview(addButton)
        
        NSLayoutConstraint.activate([
            addButton.trailingAnchor.constraint(equalTo: header.trailingAnchor, constant: -AppDesign.Spacing.md),
            addButton.centerYAnchor.constraint(equalTo: header.centerYAnchor),
            addButton.widthAnchor.constraint(equalToConstant: 20),
            addButton.heightAnchor.constraint(equalToConstant: 20),
        ])
    }
    
    @objc func addCollectionClicked(_ sender: Any) {
        let alert = NSAlert()
        alert.messageText = "New Collection"
        alert.informativeText = "Enter a name for the new collection:"
        alert.alertStyle = .informational
        alert.addButton(withTitle: "Create")
        alert.addButton(withTitle: "Cancel")
        
        let textField = NSTextField(frame: NSRect(x: 0, y: 0, width: 200, height: 24))
        textField.placeholderString = "e.g. Work Links"
        alert.accessoryView = textField
        
        guard let window = self.window else {
            if alert.runModal() == .alertFirstButtonReturn {
                let name = textField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
                if !name.isEmpty {
                    clipboardManager.createCollection(name: name)
                }
            }
            return
        }
        
        alert.beginSheetModal(for: window) { [weak self] response in
            guard response == .alertFirstButtonReturn else { return }
            let name = textField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            if !name.isEmpty {
                self?.clipboardManager.createCollection(name: name)
            }
        }
    }

    private func createDividerView() -> NSView {
        return cellFactory.createDivider()
    }

    private func createEmptyStateView() -> NSView {
        return cellFactory.createEmptyState(isSearching: !searchQuery.isEmpty)
    }

    private func createItemCellView(for item: ClipboardItem, isPinned: Bool, pinLabel: String? = nil) -> NSView {
        return cellFactory.createItemCell(
            for: item,
            isPinned: isPinned,
            pinTag: pinTag(for: item),
            onCopy: #selector(copyItem(_:)),
            onPin: #selector(togglePin(_:)),
            pinLabel: pinLabel,
            onEditLabel: isPinned ? #selector(editLabelFromButton(_:)) : nil
        )
    }
}
