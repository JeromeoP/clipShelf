import Cocoa

extension ClipboardWindowController {

    // MARK: - Search

    func performSearch(_ query: String) {
        let trimmedQuery = query.trimmingCharacters(in: .whitespaces).lowercased()
        searchQuery = trimmedQuery
        
        guard !trimmedQuery.isEmpty else {
            filteredPinnedItems = []
            filteredUnpinnedItems = []
            displayedUnpinnedCount = Layout.initialLoadCount
            rebuildDataSource()
            tableView?.reloadData()
            scrollToTop()
            return
        }
        
        let searchResults = clipboardManager.searchDatabase(query: trimmedQuery, limit: 1000)
        
        filteredPinnedItems = []
        filteredUnpinnedItems = searchResults
        
        displayedUnpinnedCount = filteredUnpinnedItems.count
        
        Logger.log("Search '\(trimmedQuery)' found \(searchResults.count) results (\(filteredPinnedItems.count) pinned, \(filteredUnpinnedItems.count) unpinned)", category: Logger.ui)
        
        rebuildDataSource()
        tableView?.reloadData()
        scrollToTop()
    }

    @objc func searchFieldChanged(_ sender: NSSearchField) {
        let query = sender.stringValue
        
        searchWorkItem?.cancel()
        
        let workItem = DispatchWorkItem { [weak self] in
            self?.performSearch(query)
        }
        searchWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: workItem)
    }
}
