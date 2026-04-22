import Cocoa

/// Handles search indexing and filtering for clipboard items
final class ClipboardSearchEngine {
    private var searchableTextCache: [Int: String] = [:]
    private let searchDebounceMs: TimeInterval = 0.05
    
    func buildIndex(from items: [ClipboardItem], pinLabels: [ClipboardItem: String] = [:]) {
        searchableTextCache.removeAll(keepingCapacity: true)
        
        for (index, item) in items.enumerated() {
            var searchableText = item.searchableText
            if let label = pinLabels[item] {
                searchableText += " " + label
            }
            if !searchableText.isEmpty {
                searchableTextCache[index] = searchableText
            }
        }
        
        Logger.log("Built search cache for \(searchableTextCache.count) items", category: Logger.ui)
    }
    
    func search(query: String, pinnedItems: [ClipboardItem], unpinnedItems: [ClipboardItem], pinLabels: [ClipboardItem: String] = [:]) -> (pinned: [ClipboardItem], unpinned: [ClipboardItem]) {
        let trimmedQuery = query.trimmingCharacters(in: .whitespaces)
        
        guard !trimmedQuery.isEmpty else {
            return (pinned: [], unpinned: [])
        }
        
        let allItems = pinnedItems + unpinnedItems
        
        var substringMatches = Set<Int>()
        for index in 0..<allItems.count {
            let searchableText: String
            if let cached = searchableTextCache[index] {
                searchableText = cached
            } else {
                var text = allItems[index].searchableText
                if let label = pinLabels[allItems[index]] {
                    text += " " + label
                }
                searchableTextCache[index] = text
                searchableText = text
            }
            
            if searchableText.localizedStandardContains(trimmedQuery) {
                substringMatches.insert(index)
            }
        }
        
        guard !substringMatches.isEmpty else {
            return (pinned: [], unpinned: [])
        }
        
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
