import Cocoa

// MARK: - Metadata Structures

struct URLMetadata: Codable, Hashable {
    var title: String?
    var domain: String?
    
    init(title: String? = nil, domain: String? = nil) {
        self.title = title
        self.domain = domain
    }
}

struct FileMetadata: Codable, Hashable {
    var fileName: String
    var fileSize: Int64?
    var modificationDate: Date?
    var fileType: String?
    
    init(fileName: String, fileSize: Int64? = nil, modificationDate: Date? = nil, fileType: String? = nil) {
        self.fileName = fileName
        self.fileSize = fileSize
        self.modificationDate = modificationDate
        self.fileType = fileType
    }
}

struct CodeMetadata: Codable, Hashable {
    var language: String?
    
    init(language: String? = nil) {
        self.language = language
    }
}

// MARK: - ClipboardItem Enum

enum ClipboardItem: Codable, Hashable {
    case text(String)
    case image(Data)
    case url(String, URLMetadata?)
    case file(URL, FileMetadata)
    case richText(Data) // NSAttributedString as Data
    case code(String, CodeMetadata?)
    
    var isText: Bool {
        switch self {
        case .text(_): return true
        case .url(_, _), .code(_, _): return true // URLs and code are text-based
        default: return false
        }
    }
    
    // Generate stable ID for fast lookups
    var id: String {
        switch self {
        case .text(let str):
            return "text_\(str.prefix(100).hashValue)"
        case .image(let data):
            return "image_\(data.prefix(1000).hashValue)"
        case .url(let url, _):
            return "url_\(url.prefix(100).hashValue)"
        case .file(let fileURL, _):
            return "file_\(fileURL.path.hashValue)"
        case .richText(let data):
            return "richtext_\(data.prefix(1000).hashValue)"
        case .code(let code, _):
            return "code_\(code.prefix(100).hashValue)"
        }
    }
    
    // Get text representation for search
    var searchableText: String {
        switch self {
        case .text(let str):
            return str
        case .url(let url, let metadata):
            var result = url
            if let title = metadata?.title {
                result += " \(title)"
            }
            if let domain = metadata?.domain {
                result += " \(domain)"
            }
            return result
        case .file(let fileURL, let metadata):
            var result = fileURL.path
            result += " \(metadata.fileName)"
            if let fileType = metadata.fileType {
                result += " \(fileType)"
            }
            return result
        case .richText(let data):
            // Extract plain text from NSAttributedString
            if let attributedString = try? NSKeyedUnarchiver.unarchivedObject(ofClass: NSAttributedString.self, from: data) {
                return attributedString.string
            }
            return ""
        case .code(let code, _):
            return code
        case .image(_):
            return "" // Images aren't searchable by text
        }
    }
    
    // For UserDefaults storage
    private enum CodingKeys: String, CodingKey {
        case type, content, url, metadata, filePath, language
    }
    
    private enum ItemType: String, Codable {
        case text, image, url, file, richText, code
    }
    
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let type = try container.decode(ItemType.self, forKey: .type)
        switch type {
        case .text:
            let text = try container.decode(String.self, forKey: .content)
            self = .text(text)
        case .image:
            let data = try container.decode(Data.self, forKey: .content)
            self = .image(data)
        case .url:
            let url = try container.decode(String.self, forKey: .url)
            let metadata = try? container.decode(URLMetadata.self, forKey: .metadata)
            self = .url(url, metadata)
        case .file:
            let filePath = try container.decode(String.self, forKey: .filePath)
            let fileURL = URL(fileURLWithPath: filePath)
            let metadata = try container.decode(FileMetadata.self, forKey: .metadata)
            self = .file(fileURL, metadata)
        case .richText:
            let data = try container.decode(Data.self, forKey: .content)
            self = .richText(data)
        case .code:
            let code = try container.decode(String.self, forKey: .content)
            let metadata = try? container.decode(CodeMetadata.self, forKey: .metadata)
            self = .code(code, metadata)
        }
    }
    
    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .text(let string):
            try container.encode(ItemType.text, forKey: .type)
            try container.encode(string, forKey: .content)
        case .image(let data):
            try container.encode(ItemType.image, forKey: .type)
            try container.encode(data, forKey: .content)
        case .url(let url, let metadata):
            try container.encode(ItemType.url, forKey: .type)
            try container.encode(url, forKey: .url)
            if let metadata = metadata {
                try container.encode(metadata, forKey: .metadata)
            }
        case .file(let fileURL, let metadata):
            try container.encode(ItemType.file, forKey: .type)
            try container.encode(fileURL.path, forKey: .filePath)
            try container.encode(metadata, forKey: .metadata)
        case .richText(let data):
            try container.encode(ItemType.richText, forKey: .type)
            try container.encode(data, forKey: .content)
        case .code(let code, let metadata):
            try container.encode(ItemType.code, forKey: .type)
            try container.encode(code, forKey: .content)
            if let metadata = metadata {
                try container.encode(metadata, forKey: .metadata)
            }
        }
    }
}

extension Notification.Name {
    static let clipboardHistoryDidChange = Notification.Name("clipboardHistoryDidChange")
    static let shouldShowShortcutTip = Notification.Name("shouldShowShortcutTip")
}

enum ClipboardChangeType {
    case itemAdded(ClipboardItem, at: Int)
    case itemRemoved(at: Int)
    case itemMovedToTop(ClipboardItem, from: Int) // Duplicate copied - moved to top
    case itemPinned(ClipboardItem)
    case itemUnpinned(ClipboardItem)
    case fullRebuild // For major changes like clearing all
}

final class ClipboardManager {
    private var clipboardHistory: [ClipboardItem] = []
    private var pinnedItems: [ClipboardItem] = []
    private var pinnedSet: Set<ClipboardItem> = [] // O(1) lookup cache
    private var maxImageSize: CGFloat {
        return CGFloat(UserDefaults.standard.maxImageSize)
    }
    private(set) var lastChangeCount: Int = NSPasteboard.general.changeCount
    private var clipboardTimer: Timer?
    private var shouldIgnoreNextChange = false
    private var itemToMoveToTop: ClipboardItem?
    
    // SQLite database for storage
    private var database: ClipboardDatabase?
    
    // Legacy UserDefaults keys for migration
    private let historyKey = UserDefaults.Keys.clipboardHistory
    private let pinnedKey = UserDefaults.Keys.pinnedClipboardItems
    
    // Paste monitoring for shortcut tip
    private var pasteDetectionCount = 0
    private var lastPasteCheckTime: Date?
    private let pasteThreshold = 5 // Show tip after 5 pastes
    private let pasteTimeWindow: TimeInterval = 300 // Within 5 minutes
    
    init() {
        Logger.log("Initializing ClipboardManager", category: Logger.clipboard)
        
        // Initialize SQLite database
        do {
            database = try ClipboardDatabase()
            Logger.log("SQLite database initialized", category: Logger.clipboard)
            
            // Migrate from UserDefaults if needed
            migrateFromUserDefaults()
            
            // Load data from database
            loadFromDatabase()
        } catch {
            Logger.logError(error, message: "Failed to initialize database, falling back to UserDefaults", category: Logger.clipboard)
            // Fallback to UserDefaults if database fails
            loadClipboardHistory()
        }
        
        startMonitoringClipboard()
    }
    
    deinit {
        stopMonitoringClipboard()
    }
    
    private func loadClipboardHistory() {
        Logger.log("Loading clipboard history from UserDefaults (legacy)", category: Logger.clipboard)
        if let savedData = UserDefaults.standard.data(forKey: historyKey),
           let savedHistory = try? JSONDecoder().decode([ClipboardItem].self, from: savedData) {
            clipboardHistory = savedHistory
            Logger.log("Loaded \(savedHistory.count) items from history", category: Logger.clipboard)
        }
        if let pinnedData = UserDefaults.standard.data(forKey: pinnedKey),
           let savedPinned = try? JSONDecoder().decode([ClipboardItem].self, from: pinnedData) {
            pinnedItems = savedPinned
            pinnedSet = Set(savedPinned) // Build lookup cache
            Logger.log("Loaded \(savedPinned.count) pinned items", category: Logger.clipboard)
        }
    }
    
    private func loadFromDatabase() {
        guard let database = database else { return }
        
        do {
            // Load pinned items
            pinnedItems = try database.fetchPinnedItems()
            pinnedSet = Set(pinnedItems)
            Logger.log("Loaded \(pinnedItems.count) pinned items from database", category: Logger.clipboard)
            
            // Load all unpinned items for in-memory cache
            clipboardHistory = try database.fetchUnpinnedItems(limit: 1000, offset: 0)
            Logger.log("Loaded \(clipboardHistory.count) items from database", category: Logger.clipboard)
        } catch {
            Logger.logError(error, message: "Failed to load from database", category: Logger.clipboard)
        }
    }
    
    private func migrateFromUserDefaults() {
        guard let database = database else { return }
        
        // Check if we've already migrated
        let migrationKey = "HasMigratedToSQLite"
        if UserDefaults.standard.bool(forKey: migrationKey) {
            Logger.log("Already migrated to SQLite, skipping migration", category: Logger.clipboard)
            return
        }
        
        Logger.log("Starting migration from UserDefaults to SQLite", category: Logger.clipboard)
        
        // Load data from UserDefaults
        var itemsToMigrate: [ClipboardItem] = []
        var pinnedItemsToMigrate: [ClipboardItem] = []
        
        if let savedData = UserDefaults.standard.data(forKey: historyKey),
           let savedHistory = try? JSONDecoder().decode([ClipboardItem].self, from: savedData) {
            itemsToMigrate = savedHistory
            Logger.log("Found \(savedHistory.count) items to migrate", category: Logger.clipboard)
        }
        
        if let pinnedData = UserDefaults.standard.data(forKey: pinnedKey),
           let savedPinned = try? JSONDecoder().decode([ClipboardItem].self, from: pinnedData) {
            pinnedItemsToMigrate = savedPinned
            Logger.log("Found \(savedPinned.count) pinned items to migrate", category: Logger.clipboard)
        }
        
        // Nothing to migrate
        if itemsToMigrate.isEmpty && pinnedItemsToMigrate.isEmpty {
            Logger.log("No data to migrate", category: Logger.clipboard)
            UserDefaults.standard.set(true, forKey: migrationKey)
            return
        }
        
        var migratedCount = 0
        var migratedPinnedCount = 0
        
        // Migrate unpinned items (newest first)
        for item in itemsToMigrate {
            do {
                _ = try database.insertOrMoveToTop(item)
                migratedCount += 1
            } catch {
                Logger.log("Failed to migrate item: \(error)", level: .warning, category: Logger.clipboard)
            }
        }
        
        // Migrate pinned items
        for item in pinnedItemsToMigrate {
            do {
                _ = try database.insertOrMoveToTop(item)
                try database.togglePin(item)
                migratedPinnedCount += 1
            } catch {
                Logger.log("Failed to migrate pinned item: \(error)", level: .warning, category: Logger.clipboard)
            }
        }
        
        Logger.log("Migration complete: \(migratedCount) items, \(migratedPinnedCount) pinned items", category: Logger.clipboard)
        
        // Mark migration as complete
        UserDefaults.standard.set(true, forKey: migrationKey)
        
        // Clear UserDefaults to free up space (optional, but recommended)
        UserDefaults.standard.removeObject(forKey: historyKey)
        UserDefaults.standard.removeObject(forKey: pinnedKey)
        Logger.log("Cleared legacy UserDefaults data", category: Logger.clipboard)
    }

    func startMonitoringClipboard() {
        Logger.log("Starting clipboard monitoring", category: Logger.clipboard)
        
        if clipboardTimer != nil {
            Logger.log("Timer already exists, stopping existing timer", level: .warning, category: Logger.clipboard)
            stopMonitoringClipboard()
        }
        
        // Create timer on main run loop for UI updates
        clipboardTimer = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in
            self?.checkClipboard()
        }
        RunLoop.main.add(clipboardTimer!, forMode: .common)
    }

    func stopMonitoringClipboard() {
        Logger.log("Stopping clipboard monitoring", category: Logger.clipboard)
        clipboardTimer?.invalidate()
        clipboardTimer = nil
    }
    
    /// Tell the clipboard manager to ignore the next pasteboard change and move the specified item to top
    /// This is used when copying items from the app itself to prevent duplicates
    func ignoreNextPasteboardChange(moveToTop item: ClipboardItem) {
        shouldIgnoreNextChange = true
        itemToMoveToTop = item
    }

    private func checkClipboard() {
        let pasteboard = NSPasteboard.general
        let currentChangeCount = pasteboard.changeCount
        
        guard currentChangeCount != lastChangeCount else { return }
        
        // Check if we should ignore this change (e.g., when copying from the app itself)
        if shouldIgnoreNextChange {
            Logger.log("Ignoring clipboard change (app-initiated copy), moving item to top", category: Logger.clipboard)
            shouldIgnoreNextChange = false
            lastChangeCount = currentChangeCount
            
            // Move the specified item to the top
            if let item = itemToMoveToTop {
                itemToMoveToTop = nil
                do {
                    if let database = database {
                        // Use database to move item to top
                        _ = try database.insertOrMoveToTop(item)
                        loadFromDatabase()
                        
                        NotificationCenter.default.post(
                            name: .clipboardHistoryDidChange,
                            object: nil,
                            userInfo: ["changeType": ClipboardChangeType.itemMovedToTop(item, from: 0)]
                        )
                    } else {
                        // Legacy: move item to top in memory
                        if pinnedSet.contains(item) {
                            // Item is pinned, don't move it
                            return
                        }
                        
                        // Remove from current position
                        clipboardHistory.removeAll(where: { $0 == item })
                        // Insert at top
                        clipboardHistory.insert(item, at: 0)
                        
                        NotificationCenter.default.post(
                            name: .clipboardHistoryUpdated,
                            object: nil
                        )
                    }
                } catch {
                    Logger.logError(error, message: "Failed to move item to top", category: Logger.clipboard)
                }
            }
            return
        }
        
        Logger.log("Clipboard change detected (count: \(currentChangeCount))", category: Logger.clipboard)
        
        // Check if this might be a paste operation (same content, different change count)
        let isPotentialPaste = (currentChangeCount == lastChangeCount + 1)
        if isPotentialPaste {
            detectPasteActivity()
        }
        
        lastChangeCount = currentChangeCount
        
        do {
            if let item = detectContentType(from: pasteboard) {
                try addToHistory(item)
                let itemType = typeDescription(for: item)
                Logger.log("Added \(itemType) to clipboard history", category: Logger.clipboard)
            }
        } catch {
            Logger.logError(error, message: "Failed to add item to clipboard history", category: Logger.clipboard)
        }
    }
    
    private func typeDescription(for item: ClipboardItem) -> String {
        switch item {
        case .text(_): return "text"
        case .image(_): return "image"
        case .url(_, _): return "URL"
        case .file(_, _): return "file"
        case .richText(_): return "rich text"
        case .code(_, _): return "code"
        }
    }
    
    private func detectPasteActivity() {
        // Don't show tip if user has dismissed it
        if UserDefaults.standard.neverShowShortcutTip {
            return
        }
        
        let now = Date()
        
        // Reset count if too much time has passed
        if let lastCheck = lastPasteCheckTime, now.timeIntervalSince(lastCheck) > pasteTimeWindow {
            pasteDetectionCount = 0
        }
        
        pasteDetectionCount += 1
        lastPasteCheckTime = now
        
        Logger.log("Paste activity detected (count: \(pasteDetectionCount))", category: Logger.clipboard)
        
        // Show tip if threshold reached
        if pasteDetectionCount >= pasteThreshold {
            Logger.log("Paste threshold reached, showing shortcut tip", category: Logger.clipboard)
            DispatchQueue.main.async {
                NotificationCenter.default.post(name: .shouldShowShortcutTip, object: nil)
            }
            // Reset count so we don't spam the user
            pasteDetectionCount = 0
        }
    }
    
    private func itemsEqual(_ lhs: ClipboardItem, _ rhs: ClipboardItem) -> Bool {
        switch (lhs, rhs) {
        case (.text(let a), .text(let b)): return a == b
        case (.image(let a), .image(let b)): return a == b
        case (.url(let a, _), .url(let b, _)): return a == b
        case (.file(let a, _), .file(let b, _)): return a.path == b.path
        case (.richText(let a), .richText(let b)): return a == b
        case (.code(let a, _), .code(let b, _)): return a == b
        default: return false
        }
    }
    
    // MARK: - Content Type Detection
    
    private func detectContentType(from pasteboard: NSPasteboard) -> ClipboardItem? {
        // 1. Check for files first (highest priority)
        if let fileURLs = pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL],
           let fileURL = fileURLs.first,
           fileURL.isFileURL {
            let fileMetadata = createFileMetadata(for: fileURL)
            return .file(fileURL, fileMetadata)
        }
        
        // 2. Check for URL objects (browsers often copy URLs as URL objects, not just text)
        if let urlObjects = pasteboard.readObjects(forClasses: [NSURL.self], options: [:]) as? [URL],
           let url = urlObjects.first {
            if url.isFileURL {
                // This is a file URL - treat as file
                let fileMetadata = createFileMetadata(for: url)
                return .file(url, fileMetadata)
            } else {
                // This is a web URL
                let metadata = createURLMetadata(for: url)
                return .url(url.absoluteString, metadata)
            }
        }
        
        // 3. Check for public.url pasteboard type (another way browsers provide URLs)
        if let urlString = pasteboard.string(forType: .init("public.url")),
           let url = URL(string: urlString) {
            if url.isFileURL {
                // This is a file URL - treat as file
                let fileMetadata = createFileMetadata(for: url)
                return .file(url, fileMetadata)
            } else {
                // This is a web URL
                let metadata = createURLMetadata(for: url)
                return .url(url.absoluteString, metadata)
            }
        }
        
        // 4. Check for images
        if let imageData = pasteboard.data(forType: .tiff) ?? pasteboard.data(forType: .png) {
            return .image(imageData)
        }
        
        // 5. Get plain text string (needed for URL, file path, and code detection)
        guard let text = pasteboard.string(forType: .string) else {
            return nil
        }
        
        // 6. Check if text looks like a filename (has file extension)
        // This must come before URL detection to prevent filenames from being detected as URLs
        let commonExtensions = ["txt", "pdf", "doc", "docx", "xls", "xlsx", "ppt", "pptx", 
                               "jpg", "jpeg", "png", "gif", "svg", "webp",
                               "mp4", "mov", "avi", "mkv",
                               "mp3", "wav", "m4a",
                               "zip", "rar", "tar", "gz",
                               "swift", "js", "ts", "py", "java", "cpp", "c", "h", "m", "mm",
                               "html", "css", "json", "xml", "yaml", "yml",
                               "md", "sh", "bash", "zsh", "ps1"]
        let trimmedText = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let hasFileExtension = commonExtensions.contains { ext in
            trimmedText.lowercased().hasSuffix(".\(ext)")
        }
        
        // If it looks like a filename, check if file exists or treat as plain text (not URL)
        if hasFileExtension {
            // Try to detect as file path first
            if let fileURL = detectFilePath(in: text) {
                let fileMetadata = createFileMetadata(for: fileURL)
                return .file(fileURL, fileMetadata)
            }
            // If file doesn't exist but has extension, treat as plain text (not URL)
            // This prevents "meeting-notes-2024-11-02.txt" from being detected as URL
            return .text(text)
        }
        
        // 7. Check for file paths in text (file paths copied as plain text)
        // This handles cases where users copy file paths from terminal, text editors, etc.
        if let fileURL = detectFilePath(in: text) {
            let fileMetadata = createFileMetadata(for: fileURL)
            return .file(fileURL, fileMetadata)
        }
        
        // 8. Check for URLs in text (URLs copied as plain text)
        // But skip file:// URLs since we handle those in file detection above
        if let url = detectURL(in: text),
           !url.isFileURL {
            let metadata = createURLMetadata(for: url)
            return .url(url.absoluteString, metadata)
        }
        
        // 9. Check if it looks like code
        if isLikelyCode(text) {
            return .code(text, CodeMetadata(language: "code"))
        }
        
        // 10. Plain text (default)
        return .text(text)
    }
    
    private func detectFilePath(in text: String) -> URL? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        
        // First, check if it looks like a filename (has common file extension)
        // This catches filenames like "meeting-notes-2024-11-02.txt" even without path
        let commonExtensions = ["txt", "pdf", "doc", "docx", "xls", "xlsx", "ppt", "pptx", 
                               "jpg", "jpeg", "png", "gif", "svg", "webp",
                               "mp4", "mov", "avi", "mkv",
                               "mp3", "wav", "m4a",
                               "zip", "rar", "tar", "gz",
                               "swift", "js", "ts", "py", "java", "cpp", "c", "h", "m", "mm",
                               "html", "css", "json", "xml", "yaml", "yml",
                               "md", "sh", "bash", "zsh", "ps1"]
        
        // Check if text ends with a file extension
        let hasFileExtension = commonExtensions.contains { ext in
            trimmed.lowercased().hasSuffix(".\(ext)")
        }
        
        // Check if the text looks like a file path
        // File paths typically start with / or ~ and contain path components
        let isLikelyFilePath: Bool
        
        if trimmed.hasPrefix("/") {
            // Absolute path starting with /
            isLikelyFilePath = true
        } else if trimmed.hasPrefix("~/") || trimmed.hasPrefix("~") {
            // Home directory path
            isLikelyFilePath = true
        } else if trimmed.contains("/") && !trimmed.contains("://") {
            // Relative path or path-like string (but not a URL)
            // Only consider it if it doesn't look like a URL
            isLikelyFilePath = true
        } else if hasFileExtension {
            // Text ends with a file extension - likely a filename
            isLikelyFilePath = true
        } else {
            isLikelyFilePath = false
        }
        
        if isLikelyFilePath {
            // Try to create a file URL
            var fileURL: URL?
            
            if trimmed.hasPrefix("~/") {
                // Expand ~ to home directory
                let homeDir = FileManager.default.homeDirectoryForCurrentUser
                let relativePath = String(trimmed.dropFirst(2)) // Remove "~/"
                fileURL = homeDir.appendingPathComponent(relativePath)
            } else if trimmed.hasPrefix("~") && trimmed.count == 1 {
                // Just "~" means home directory
                fileURL = FileManager.default.homeDirectoryForCurrentUser
            } else if trimmed.hasPrefix("/") {
                // Try as absolute path
                fileURL = URL(fileURLWithPath: trimmed)
            } else if hasFileExtension {
                // For filenames without path, try in current directory or home directory
                // First try current directory (where app is running)
                let currentDir = FileManager.default.currentDirectoryPath
                let currentPath = (currentDir as NSString).appendingPathComponent(trimmed)
                if FileManager.default.fileExists(atPath: currentPath) {
                    fileURL = URL(fileURLWithPath: currentPath)
                } else {
                    // Try in home directory
                    let homeDir = FileManager.default.homeDirectoryForCurrentUser
                    fileURL = homeDir.appendingPathComponent(trimmed)
                }
            } else {
                // Try as absolute path
                fileURL = URL(fileURLWithPath: trimmed)
            }
            
            // Verify the file actually exists and is not a directory
            if let url = fileURL,
               FileManager.default.fileExists(atPath: url.path) {
                var isDirectory: ObjCBool = false
                if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory),
                   !isDirectory.boolValue {
                    return url
                }
            } else if hasFileExtension {
                // Even if file doesn't exist, if it has a file extension and looks like a filename,
                // treat it as a file reference (user might have copied just the filename)
                // Create a URL pointing to a non-existent file (for display purposes)
                // But actually, let's not do this - only detect files that exist
                return nil
            }
        }
        
        return nil
    }
    
    private func detectURL(in text: String) -> URL? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        
        // If the entire string is just a URL (common case), try to create URL directly
        if let url = URL(string: trimmed), url.scheme != nil {
            return url
        }
        
        // Check common URL patterns
        let urlPatterns = [
            "https?://",           // http:// or https://
            "ftp://",              // ftp://
            "file://",             // file://
            "mailto:",             // mailto:
            "tel:",                // tel:
        ]
        
        for pattern in urlPatterns {
            if trimmed.lowercased().hasPrefix(pattern) {
                // Try to create URL - handle trailing characters
                if let url = URL(string: trimmed) {
                    return url
                }
                // If URL creation fails, try extracting just the URL part (before any space/newline)
                if let spaceIndex = trimmed.firstIndex(where: { $0.isWhitespace || $0.isNewline }) {
                    let urlPart = String(trimmed[..<spaceIndex])
                    if let url = URL(string: urlPart) {
                        return url
                    }
                }
            }
        }
        
        // Check for domain-like patterns (www.example.com, github.com, etc.)
        // More permissive pattern
        // BUT: Exclude things that look like filenames (end with common file extensions)
        let commonExtensions = ["txt", "pdf", "doc", "docx", "xls", "xlsx", "ppt", "pptx", 
                               "jpg", "jpeg", "png", "gif", "svg", "webp",
                               "mp4", "mov", "avi", "mkv",
                               "mp3", "wav", "m4a",
                               "zip", "rar", "tar", "gz",
                               "swift", "js", "ts", "py", "java", "cpp", "c", "h", "m", "mm",
                               "html", "css", "json", "xml", "yaml", "yml",
                               "md", "sh", "bash", "zsh", "ps1"]
        let looksLikeFilename = commonExtensions.contains { ext in
            trimmed.lowercased().hasSuffix(".\(ext)")
        }
        
        // Don't detect URLs if it looks like a filename
        guard !looksLikeFilename else {
            return nil
        }
        
        let domainPattern = #"^(https?://)?(www\.)?[a-zA-Z0-9]([a-zA-Z0-9\-]{0,61}[a-zA-Z0-9])?(\.[a-zA-Z0-9]([a-zA-Z0-9\-]{0,61}[a-zA-Z0-9])?)*\.[a-zA-Z]{2,}(/.*)?$"#
        if trimmed.range(of: domainPattern, options: .regularExpression) != nil {
            // Extract just the URL part if there are spaces/newlines
            let urlPart: String
            if let spaceIndex = trimmed.firstIndex(where: { $0.isWhitespace || $0.isNewline }) {
                urlPart = String(trimmed[..<spaceIndex])
            } else {
                urlPart = trimmed
            }
            
            // Add https:// if not present
            if urlPart.hasPrefix("http://") || urlPart.hasPrefix("https://") {
                if let url = URL(string: urlPart) {
                    return url
                }
            } else {
                if let url = URL(string: "https://\(urlPart)") {
                    return url
                }
            }
        }
        
        return nil
    }
    
    private func createURLMetadata(for url: URL) -> URLMetadata? {
        let domain = url.host
        // Note: Fetching title would require async HTTP request - skip for now
        return URLMetadata(domain: domain)
    }
    
    private func createFileMetadata(for fileURL: URL) -> FileMetadata {
        let fileName = fileURL.lastPathComponent
        var fileSize: Int64?
        var modificationDate: Date?
        var fileType: String?
        
        if let attributes = try? FileManager.default.attributesOfItem(atPath: fileURL.path) {
            if let size = attributes[.size] as? Int64 {
                fileSize = size
            }
            if let modDate = attributes[.modificationDate] as? Date {
                modificationDate = modDate
            }
        }
        
        // Get file type from extension
        let pathExtension = fileURL.pathExtension.lowercased()
        if !pathExtension.isEmpty {
            fileType = pathExtension
        }
        
        return FileMetadata(
            fileName: fileName,
            fileSize: fileSize,
            modificationDate: modificationDate,
            fileType: fileType
        )
    }
    
    private func isLikelyCode(_ text: String) -> Bool {
        // Be more conservative - only detect code if we're very confident
        // This prevents false positives like detecting Swift deinit blocks as JavaScript
        
        // Check for clear code patterns that are unlikely to appear in normal text
        let clearCodePatterns = [
            text.contains("func ") && text.contains("("),  // Swift function signature
            text.contains("function ") && text.contains("{"),  // JavaScript function
            text.contains("class ") && (text.contains("{") || text.contains(":")),  // Class definition
            text.contains("def ") && text.contains(":"),  // Python function
            text.contains("import ") && text.contains("from "),  // Python import
            text.contains("<?php"),  // PHP
            text.contains("SELECT ") && text.contains("FROM "),  // SQL
        ]
        
        // Must have at least one clear code pattern
        guard clearCodePatterns.contains(true) else {
            return false
        }
        
        // Additional checks to be sure:
        // 1. Should have multiple lines (code snippets are usually multi-line)
        let lineCount = text.components(separatedBy: .newlines).count
        if lineCount < 3 {
            // For very short snippets, require more indicators
            let hasKeywords = text.contains("func ") || text.contains("function ") || text.contains("class ") || text.contains("def ") || (text.contains("if") && (text.contains("return") || text.contains("break") || text.contains("continue") || text.contains("throw") || text.contains("=")))
            let hasStructure = (text.contains("{") && text.contains("}")) || (text.contains("(") && text.contains(")"))
            return hasKeywords && hasStructure && lineCount >= 2
        }
        
        // 2. Should have balanced brackets/parentheses (suggests code structure)
        let hasBalancedBrackets = text.filter { $0 == "{" }.count == text.filter { $0 == "}" }.count && text.contains("{")
        let hasBalancedParens = text.filter { $0 == "(" }.count == text.filter { $0 == ")" }.count && text.contains("(")
        
        // 3. Should have indentation (suggests code formatting)
        let hasIndentation = text.contains("\n    ") || text.contains("\n\t")
        
        // Require multiple indicators for reliability
        let indicators = [hasBalancedBrackets, hasBalancedParens, hasIndentation]
        let indicatorCount = indicators.filter { $0 }.count
        
        // Need at least 2 out of 3 structural indicators, or 1 indicator with clear keyword pattern
        return indicatorCount >= 2 || (indicatorCount >= 1 && clearCodePatterns.filter { $0 }.count >= 1)
    }
    
    
    private func hasAttributes(_ attributedString: NSAttributedString) -> Bool {
        var hasAttrs = false
        attributedString.enumerateAttributes(in: NSRange(location: 0, length: attributedString.length)) { attributes, _, _ in
            if attributes.count > 0 {
                hasAttrs = true
            }
        }
        return hasAttrs
    }
    
    private func addToHistory(_ item: ClipboardItem) throws {
        // If using SQLite, use database
        if let database = database {
            // For images, compress on background thread
            if case .image(let rawImageData) = item {
                if let image = NSImage(data: rawImageData) {
                    DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                        guard let self = self else { return }
                        guard let compressedData = self.compressImage(image) else {
                            Logger.log("Image too large or invalid, skipping", level: .warning, category: Logger.clipboard)
                            return
                        }
                        
                        let processedItem = ClipboardItem.image(compressedData)
                        
                        do {
                            let result = try database.insertOrMoveToTop(processedItem)
                            
                            // Update in-memory cache on main thread
                            DispatchQueue.main.async {
                                // Reload from database to stay in sync
                                self.loadFromDatabase()
                                
                                let changeType: ClipboardChangeType = {
                                    switch result {
                                    case .inserted:
                                        return .itemAdded(processedItem, at: 0)
                                    case .movedToTop:
                                        return .itemMovedToTop(processedItem, from: -1)
                                    }
                                }()
                                
                                NotificationCenter.default.post(
                                    name: .clipboardHistoryDidChange,
                                    object: nil,
                                    userInfo: ["changeType": changeType]
                                )
                            }
                        } catch {
                            Logger.logError(error, message: "Failed to save image to database", category: Logger.clipboard)
                        }
                    }
                } else {
                    Logger.log("Failed to create NSImage from clipboard data", level: .warning, category: Logger.clipboard)
                }
                return
            }
            
            // For text items, save immediately
            do {
                let result = try database.insertOrMoveToTop(item)
                
                // Reload from database to stay in sync
                loadFromDatabase()
                
                let changeType: ClipboardChangeType = {
                    switch result {
                    case .inserted:
                        return .itemAdded(item, at: 0)
                    case .movedToTop:
                        return .itemMovedToTop(item, from: -1)
                    }
                }()
                
                NotificationCenter.default.post(
                    name: .clipboardHistoryDidChange,
                    object: nil,
                    userInfo: ["changeType": changeType]
                )
            } catch {
                Logger.logError(error, message: "Failed to save item to database", category: Logger.clipboard)
            }
            return
        }
        
        // LEGACY: Fallback to UserDefaults if database not available
        // For images, check for duplicates BEFORE compression
        // (compression creates slightly different data each time)
        if case .image(let rawImageData) = item {
            // Check if this exact image already exists
            if let existingIndex = clipboardHistory.firstIndex(where: { existingItem in
                if case .image(let existingData) = existingItem {
                    // Compare raw image data by creating images and comparing pixel data
                    return areImagesEqual(rawImageData, existingData)
                }
                return false
            }) {
                // Duplicate image found! Move existing to top (reuse compressed data)
                if existingIndex == 0 {
                    // Already at top, nothing to do
                    return
                }
                
                let existingItem = clipboardHistory[existingIndex]
                clipboardHistory.remove(at: existingIndex)
                clipboardHistory.insert(existingItem, at: 0)
                
                saveHistory()
                
                Logger.log("Moving duplicate image from position \(existingIndex) to top", category: Logger.clipboard)
                NotificationCenter.default.post(
                    name: .clipboardHistoryDidChange,
                    object: nil,
                    userInfo: ["changeType": ClipboardChangeType.itemMovedToTop(existingItem, from: existingIndex)]
                )
                return
            }
            
            // New image - compress it on background thread to avoid blocking UI
            if let image = NSImage(data: rawImageData) {
                DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                    guard let self = self else { return }
                    guard let compressedData = self.compressImage(image) else {
                        Logger.log("Image too large or invalid, skipping", level: .warning, category: Logger.clipboard)
                        return
                    }
                    
                    let processedItem = ClipboardItem.image(compressedData)
                    
                    // Update on main thread
                    DispatchQueue.main.async {
                        self.clipboardHistory.insert(processedItem, at: 0)
                        self.saveHistory()
                        
                        NotificationCenter.default.post(
                            name: .clipboardHistoryDidChange,
                            object: nil,
                            userInfo: ["changeType": ClipboardChangeType.itemAdded(processedItem, at: 0)]
                        )
                    }
                }
            } else {
                Logger.log("Failed to create NSImage from clipboard data", level: .warning, category: Logger.clipboard)
            }
            return
        }
        
        // For text, use standard Hashable equality
        if let existingIndex = clipboardHistory.firstIndex(of: item) {
            // Duplicate found! Move to top behavior
            if existingIndex == 0 {
                // Already at top, nothing to do
                return
            }
            
            // Remove from old position
            clipboardHistory.remove(at: existingIndex)
            
            // Insert at top
            clipboardHistory.insert(item, at: 0)
            
            // Save after change
            saveHistory()
            
            // Notify with move-to-top change type
            Logger.log("Moving duplicate item from position \(existingIndex) to top", category: Logger.clipboard)
            NotificationCenter.default.post(
                name: .clipboardHistoryDidChange,
                object: nil,
                userInfo: ["changeType": ClipboardChangeType.itemMovedToTop(item, from: existingIndex)]
            )
        } else {
            // New text item - add to top
            clipboardHistory.insert(item, at: 0)
            
            // Save after change
            saveHistory()
            
            // Post notification for UI update with change info
            NotificationCenter.default.post(
                name: .clipboardHistoryDidChange,
                object: nil,
                userInfo: ["changeType": ClipboardChangeType.itemAdded(item, at: 0)]
            )
        }
    }
    
    private func areImagesEqual(_ data1: Data, _ data2: Data) -> Bool {
        // Fast path: if data is identical, images are identical
        if data1 == data2 {
            return true
        }
        
        // Quick size check - if sizes differ significantly, images are different
        if abs(data1.count - data2.count) > data1.count / 10 {
            return false
        }
        
        // Compare first 1KB and last 1KB for quick mismatch detection
        let sampleSize = min(1024, data1.count, data2.count)
        if sampleSize > 0 {
            let prefix1 = data1.prefix(sampleSize)
            let prefix2 = data2.prefix(sampleSize)
            if prefix1 != prefix2 {
                return false
            }
            
            // Compare suffixes if data is large enough
            if data1.count > sampleSize * 2 && data2.count > sampleSize * 2 {
                let suffix1 = data1.suffix(sampleSize)
                let suffix2 = data2.suffix(sampleSize)
                if suffix1 != suffix2 {
                    return false
                }
            }
        }
        
        // Only create images if we haven't ruled them out yet
        guard let image1 = NSImage(data: data1),
              let image2 = NSImage(data: data2) else {
            return false
        }
        
        // Compare dimensions first (cheap check)
        guard image1.size == image2.size else {
            return false
        }
        
        // Get representations for pixel dimension comparison
        guard let rep1 = image1.representations.first,
              let rep2 = image2.representations.first else {
            // Fallback to size comparison
            return image1.size == image2.size
        }
        
        // Compare pixel dimensions
        return rep1.pixelsWide == rep2.pixelsWide && 
               rep1.pixelsHigh == rep2.pixelsHigh
    }
    
    private func compressImage(_ image: NSImage) -> Data? {
        // Validate that the image has underlying CGImage data
        guard let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            return nil
        }
        
        let ratio = min(maxImageSize / image.size.width, maxImageSize / image.size.height, 1.0)
        let newSize = NSSize(width: image.size.width * ratio, height: image.size.height * ratio)
        
        // Modern approach using CGContext (non-deprecated, faster)
        let width = Int(newSize.width)
        let height = Int(newSize.height)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue
        
        guard let context = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: bitmapInfo
        ) else {
            return nil
        }
        
        // Draw the scaled image
        context.interpolationQuality = .high
        let rect = CGRect(x: 0, y: 0, width: newSize.width, height: newSize.height)
        context.draw(cgImage, in: rect)
        
        // Get the scaled CGImage from context
        guard let scaledCGImage = context.makeImage() else {
            return nil
        }
        
        // Convert to high-quality JPEG data (0.9 quality for excellent results)
        let bitmapRep = NSBitmapImageRep(cgImage: scaledCGImage)
        return bitmapRep.representation(using: .jpeg, properties: [.compressionFactor: 0.9])
    }
    
    // LEGACY: Save methods for UserDefaults fallback only
    private func saveHistory() {
        // Only used when database is not available
        guard database == nil else { return }
        
        let maxTotalSize = 2_000_000 // 2MB limit for UserDefaults
        
        if let encodedData = try? JSONEncoder().encode(clipboardHistory) {
            if encodedData.count < maxTotalSize {
                UserDefaults.standard.set(encodedData, forKey: historyKey)
                Logger.log("Successfully saved clipboard history to UserDefaults", category: Logger.clipboard)
            } else {
                Logger.log("History too large, removing oldest images (text items are preserved)", level: .warning, category: Logger.clipboard)
                // Only remove images, never remove text items
                var index = clipboardHistory.count - 1
                while index >= 0 && clipboardHistory.count > 1 {
                    let item = clipboardHistory[index]
                    if case .image = item {
                        clipboardHistory.remove(at: index)
                        if let newData = try? JSONEncoder().encode(clipboardHistory),
                           newData.count < maxTotalSize {
                            UserDefaults.standard.set(newData, forKey: historyKey)
                            break
                        }
                    } else if case .file = item {
                        clipboardHistory.remove(at: index)
                        if let newData = try? JSONEncoder().encode(clipboardHistory),
                           newData.count < maxTotalSize {
                            UserDefaults.standard.set(newData, forKey: historyKey)
                            break
                        }
                    }
                    index -= 1
                }
            }
        }
    }
    
    private func savePinned() {
        // Only used when database is not available
        guard database == nil else { return }
        
        if let encoded = try? JSONEncoder().encode(pinnedItems) {
            UserDefaults.standard.set(encoded, forKey: pinnedKey)
        }
    }

    // MARK: - Public API

    func getHistory() -> [ClipboardItem] {
        return clipboardHistory
    }
    
    func getPinnedItems() -> [ClipboardItem] {
        return pinnedItems
    }
    
    func getUnpinnedHistory() -> [ClipboardItem] {
        // O(n) instead of O(n²) using Set lookup
        return clipboardHistory.filter { !pinnedSet.contains($0) }
    }
    
    func isPinned(_ item: ClipboardItem) -> Bool {
        // O(1) lookup instead of O(n)
        return pinnedSet.contains(item)
    }
    
    func togglePin(_ item: ClipboardItem) {
        if let database = database {
            // Use database
            do {
                let wasPinned = pinnedSet.contains(item)
                try database.togglePin(item)
                
                // Reload from database
                loadFromDatabase()
                
                let changeType: ClipboardChangeType = wasPinned ? .itemUnpinned(item) : .itemPinned(item)
                NotificationCenter.default.post(
                    name: .clipboardHistoryDidChange,
                    object: nil,
                    userInfo: ["changeType": changeType]
                )
            } catch {
                Logger.logError(error, message: "Failed to toggle pin in database", category: Logger.clipboard)
            }
            return
        }
        
        // LEGACY: UserDefaults fallback
        if pinnedSet.contains(item) {
            // Unpinning - remove from pinned and add to top of history
            if let idx = pinnedItems.firstIndex(of: item) {
                let unpinnedItem = pinnedItems.remove(at: idx)
                pinnedSet.remove(unpinnedItem) // Update Set cache
                
                // Remove from history if it exists (to avoid duplicates)
                clipboardHistory.removeAll(where: { $0 == unpinnedItem })
                
                // Insert at the top of history
                clipboardHistory.insert(unpinnedItem, at: 0)
                
                saveHistory()
            }
        } else {
            // Pinning - add to pinned items at top
            pinnedItems.insert(item, at: 0)
            pinnedSet.insert(item) // Update Set cache
        }
        savePinned()
        
        // Post appropriate notification based on pin/unpin action
        let changeType: ClipboardChangeType = pinnedSet.contains(item) ? 
            .itemPinned(item) : .itemUnpinned(item)
        NotificationCenter.default.post(
            name: .clipboardHistoryDidChange,
            object: nil,
            userInfo: ["changeType": changeType]
        )
    }
    
    func deleteItem(_ item: ClipboardItem) {
        if let database = database {
            // Use database
            do {
                try database.deleteItem(item)
                
                // Reload from database
                loadFromDatabase()
                
                NotificationCenter.default.post(
                    name: .clipboardHistoryDidChange,
                    object: nil,
                    userInfo: ["changeType": ClipboardChangeType.fullRebuild]
                )
            } catch {
                Logger.logError(error, message: "Failed to delete item from database", category: Logger.clipboard)
            }
            return
        }
        
        // LEGACY: UserDefaults fallback
        // Remove from pinned items if pinned
        if pinnedSet.contains(item) {
            if let idx = pinnedItems.firstIndex(of: item) {
                pinnedItems.remove(at: idx)
                pinnedSet.remove(item)
                savePinned()
            }
        }
        
        // Remove from history
        clipboardHistory.removeAll(where: { $0 == item })
        saveHistory()
        
        // Post notification
        NotificationCenter.default.post(
            name: .clipboardHistoryDidChange,
            object: nil,
            userInfo: ["changeType": ClipboardChangeType.fullRebuild]
        )
    }
    
    func clearHistory() {
        if let database = database {
            // Use database
            do {
                try database.clearAllHistory()
                
                // Reload from database
                loadFromDatabase()
                
                NotificationCenter.default.post(
                    name: .clipboardHistoryDidChange,
                    object: nil,
                    userInfo: ["changeType": ClipboardChangeType.fullRebuild]
                )
            } catch {
                Logger.logError(error, message: "Failed to clear history from database", category: Logger.clipboard)
            }
            return
        }
        
        // LEGACY: UserDefaults fallback
        clipboardHistory.removeAll()
        UserDefaults.standard.removeObject(forKey: historyKey)
        NotificationCenter.default.post(
            name: .clipboardHistoryDidChange,
            object: nil,
            userInfo: ["changeType": ClipboardChangeType.fullRebuild]
        )
    }
    
    // MARK: - Privacy and Data Management
    
    func handlePrivacyDataDeletion() throws {
        Logger.log("Handling privacy data deletion", category: Logger.clipboard)
        
        // Stop monitoring temporarily
        stopMonitoringClipboard()
        
        do {
            // Clear database if using SQLite
            if let database = database {
                try database.clearAllData()
                Logger.log("Cleared SQLite database", category: Logger.clipboard)
            }
            
            // Clear clipboard history
            clipboardHistory.removeAll()
            pinnedItems.removeAll()
            pinnedSet.removeAll()
            UserDefaults.standard.removePersistentDomain(forName: Bundle.main.bundleIdentifier ?? "")
            Logger.log("Cleared UserDefaults and clipboard history", category: Logger.clipboard)
            
            // Clear cache directory if it exists
            if let cacheURL = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first {
                let appCacheURL = cacheURL.appendingPathComponent(Bundle.main.bundleIdentifier ?? "")
                if FileManager.default.fileExists(atPath: appCacheURL.path) {
                    try FileManager.default.removeItem(at: appCacheURL)
                    Logger.log("Cleared cache directory", category: Logger.clipboard)
                }
            }
            
            // Reset change count
            lastChangeCount = NSPasteboard.general.changeCount
            
            // Restart monitoring
            startMonitoringClipboard()
            
            // Notify observers
            NotificationCenter.default.post(
                name: .clipboardHistoryDidChange,
                object: nil,
                userInfo: ["changeType": ClipboardChangeType.fullRebuild]
            )
            
            Logger.log("Privacy data deletion completed successfully", category: Logger.clipboard)
        } catch {
            Logger.logError(error, message: "Failed to clear cache", category: Logger.clipboard)
            // Restart monitoring even if there was an error
            startMonitoringClipboard()
            throw error
        }
    }
}
