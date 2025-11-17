import Cocoa

/// Handles search indexing and filtering for clipboard items
final class ClipboardSearchEngine {
    // Cache for searchable text to avoid repeated computation (especially for richText)
    private var searchableTextCache: [Int: String] = [:]
    private let searchDebounceMs: TimeInterval = 0.05
    
    /// Build search cache (pre-compute searchable text for performance)
    func buildIndex(from items: [ClipboardItem]) {
        // Clear old cache
        searchableTextCache.removeAll(keepingCapacity: true)
        
        // Pre-compute and cache searchable text for all items
        for (index, item) in items.enumerated() {
            let searchableText = item.searchableText.lowercased()
            if !searchableText.isEmpty {
                searchableTextCache[index] = searchableText
            }
        }
        
        Logger.log("Built search cache for \(searchableTextCache.count) items", category: Logger.ui)
    }
    
    /// Perform optimized substring search using cached searchable text
    func search(query: String, pinnedItems: [ClipboardItem], unpinnedItems: [ClipboardItem]) -> (pinned: [ClipboardItem], unpinned: [ClipboardItem]) {
        let trimmedQuery = query.trimmingCharacters(in: .whitespaces).lowercased()
        
        guard !trimmedQuery.isEmpty else {
            return (pinned: [], unpinned: [])
        }
        
        let allItems = pinnedItems + unpinnedItems
        
        // Use cached searchable text for faster substring search
        var substringMatches = Set<Int>()
        for index in 0..<allItems.count {
            // Use cache if available, otherwise compute on the fly
            let searchableText: String
            if let cached = searchableTextCache[index] {
                searchableText = cached
            } else {
                searchableText = allItems[index].searchableText.lowercased()
                searchableTextCache[index] = searchableText
            }
            
            if searchableText.contains(trimmedQuery) {
                substringMatches.insert(index)
            }
        }
        
        guard !substringMatches.isEmpty else {
            return (pinned: [], unpinned: [])
        }
        
        // Separate pinned and unpinned results
        var pinnedResults: [ClipboardItem] = []
        var unpinnedResults: [ClipboardItem] = []
        
        let pinnedCount = pinnedItems.count
        for index in substringMatches.sorted() {
            if index < pinnedCount {
                pinnedResults.append(pinnedItems[index])
            } else {
                unpinnedResults.append(unpinnedItems[index - pinnedCount])
            }
        }
        
        return (pinned: pinnedResults, unpinned: unpinnedResults)
    }
    
    var debounceInterval: TimeInterval {
        return searchDebounceMs
    }
}
