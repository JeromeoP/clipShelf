import Cocoa

@MainActor
final class ClipboardManager {
    private var clipboardHistory: [ClipboardItem] = []
    private var pinnedItems: [ClipboardItem] = []
    private var pinnedSet: Set<ClipboardItem> = []
    private var pinLabels: [ClipboardItem: String] = [:]
    private var maxImageSize: CGFloat {
        CGFloat(UserDefaults.standard.maxImageSize)
    }
    private(set) var lastChangeCount: Int = NSPasteboard.general.changeCount
    private var clipboardTimer: Timer?
    private var shouldIgnoreNextChange = false
    private var itemToMoveToTop: ClipboardItem?
    
    private var database: ClipboardDatabase?
    private let initialInMemoryLoadLimit = 250
    private let defaultLoadMoreBatchSize = 250
    
    // Collections
    private var collections: [PinnedCollection] = [.defaultCollection]
    private(set) var activeCollectionId: String = "pinned"
    
    // Legacy UserDefaults keys for migration
    private let historyKey = UserDefaults.Keys.clipboardHistory
    private let pinnedKey = UserDefaults.Keys.pinnedClipboardItems
    private static let commonFileExtensions: Set<String> = [
        "txt", "pdf", "doc", "docx", "xls", "xlsx", "ppt", "pptx",
        "jpg", "jpeg", "png", "gif", "svg", "webp",
        "mp4", "mov", "avi", "mkv",
        "mp3", "wav", "m4a",
        "zip", "rar", "tar", "gz",
        "swift", "js", "ts", "py", "java", "cpp", "c", "h", "m", "mm",
        "html", "css", "json", "xml", "yaml", "yml",
        "md", "sh", "bash", "zsh", "ps1"
    ]
    
    // Paste monitoring for shortcut tip
    private var pasteDetectionCount = 0
    private var lastPasteCheckTime: Date?
    private let pasteThreshold = 5
    private let pasteTimeWindow: TimeInterval = 300
    
    // Review prompt after real usage
    private static let reviewCopyThreshold = 10
    private static let reviewCopyCountKey = "ReviewCopyCount"
    
    init() {
        Logger.log("Initializing ClipboardManager", category: Logger.clipboard)
        bootstrapStorageAsync()
    }
    
    deinit {
        clipboardTimer?.invalidate()
        clipboardTimer = nil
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

    private nonisolated func loadClipboardHistoryFromDefaults() -> (history: [ClipboardItem], pinned: [ClipboardItem]) {
        Logger.log("Loading clipboard history from UserDefaults (legacy)", category: Logger.clipboard)

        var history: [ClipboardItem] = []
        var pinned: [ClipboardItem] = []

        if let savedData = UserDefaults.standard.data(forKey: UserDefaults.Keys.clipboardHistory),
           let savedHistory = try? JSONDecoder().decode([ClipboardItem].self, from: savedData) {
            history = savedHistory
            Logger.log("Loaded \(savedHistory.count) items from history", category: Logger.clipboard)
        }

        if let pinnedData = UserDefaults.standard.data(forKey: UserDefaults.Keys.pinnedClipboardItems),
           let savedPinned = try? JSONDecoder().decode([ClipboardItem].self, from: pinnedData) {
            pinned = savedPinned
            Logger.log("Loaded \(savedPinned.count) pinned items", category: Logger.clipboard)
        }

        return (history, pinned)
    }

    private func bootstrapStorageAsync() {
        let endTimer = Logger.startTiming("Clipboard bootstrap", category: Logger.clipboard)

        Task {
            do {
                let openedDatabase = try await Task.detached(priority: .userInitiated, operation: {
                    let db = try ClipboardDatabase()
                    Logger.log("SQLite database initialized", category: Logger.clipboard)
                    return db
                }).value

                await self.migrateFromUserDefaultsAsync(using: openedDatabase)
                await self.reloadFromDatabase(openedDatabase)
                self.database = openedDatabase
                self.startMonitoringClipboard()
                NotificationCenter.default.post(
                    name: .clipboardHistoryDidChange,
                    object: nil,
                    userInfo: ["changeType": ClipboardChangeType.fullRebuild]
                )
                endTimer()
            } catch {
                Logger.logError(error, message: "Failed to initialize database, falling back to UserDefaults", category: Logger.clipboard)
                let fallbackData = loadClipboardHistoryFromDefaults()
                self.clipboardHistory = fallbackData.history
                self.pinnedItems = fallbackData.pinned
                self.pinnedSet = Set(fallbackData.pinned)
                self.startMonitoringClipboard()
                NotificationCenter.default.post(
                    name: .clipboardHistoryDidChange,
                    object: nil,
                    userInfo: ["changeType": ClipboardChangeType.fullRebuild]
                )
                endTimer()
            }
        }
    }
    
    private func loadFromDatabase() {
        guard let database = database else { return }
        
        do {
            // Load pinned items with labels (always load all - typically small number)
            let pinnedWithLabels = try database.fetchPinnedItemsWithLabels()
            pinnedItems = pinnedWithLabels.map(\.0)
            pinnedSet = Set(pinnedItems)
            pinLabels = [:]
            for (item, label) in pinnedWithLabels {
                if let label { pinLabels[item] = label }
            }
            Logger.log("Loaded \(pinnedItems.count) pinned items from database", category: Logger.clipboard)
            
            // Load minimal initial batch for instant startup
            // Since we can search directly in database, we only need a small cache
            clipboardHistory = try database.fetchUnpinnedItems(limit: initialInMemoryLoadLimit)
            
            // Get total count for UI display
            let totalCount = try database.countUnpinnedItems()
            Logger.log("Loaded \(clipboardHistory.count) of \(totalCount) unpinned items (instant startup with database search)", category: Logger.clipboard)
            
            if totalCount > initialInMemoryLoadLimit {
                Logger.log("Note: \(totalCount - initialInMemoryLoadLimit) older items in database, available via search and scrolling", category: Logger.clipboard)
            }
        } catch {
            Logger.logError(error, message: "Failed to load from database", category: Logger.clipboard)
        }
    }

    private func reloadFromDatabase(_ database: ClipboardDatabase) async {
        let endTimer = Logger.startTiming("Reload clipboard cache from DB", category: Logger.clipboard)
        let limit = initialInMemoryLoadLimit
        let collectionId = activeCollectionId

        do {
            let (pinnedWithLabels, clipboardItems, dbCollections) = try await Task.detached(priority: .userInitiated, operation: {
                let pinned = try database.fetchPinnedItemsWithLabels(collectionId: collectionId)
                let items = try database.fetchUnpinnedItems(limit: limit)
                let cols = try database.fetchCollections()
                return (pinned, items, cols)
            }).value

            self.pinnedItems = pinnedWithLabels.map(\.0)
            self.pinnedSet = Set(self.pinnedItems)
            self.pinLabels = [:]
            for (item, label) in pinnedWithLabels {
                if let label { self.pinLabels[item] = label }
            }
            self.clipboardHistory = clipboardItems
            self.collections = dbCollections.map { PinnedCollection(id: $0.id, name: $0.name) }
            if self.collections.isEmpty {
                self.collections = [.defaultCollection]
            }
            endTimer()
        } catch {
            Logger.logError(error, message: "Failed to reload from database", category: Logger.clipboard)
            endTimer()
        }
    }

    private func hasKnownFileExtension(_ text: String) -> Bool {
        let lowercasedText = text.lowercased()
        return Self.commonFileExtensions.contains { ext in
            lowercasedText.hasSuffix(".\(ext)")
        }
    }
    
    private func migrateFromUserDefaultsAsync(using database: ClipboardDatabase) async {
        await Task.detached(priority: .userInitiated, operation: {
            self.migrateFromUserDefaultsSync(using: database)
        }).value
    }

    private nonisolated func migrateFromUserDefaultsSync(using database: ClipboardDatabase) {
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
        
        let timer = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.checkClipboard()
            }
        }
        clipboardTimer = timer
        RunLoop.main.add(timer, forMode: .common)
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
                if let database {
                    Task {
                        do {
                            try await Task.detached(priority: .userInitiated, operation: {
                                _ = try database.insertOrMoveToTop(item)
                            }).value
                            await self.reloadFromDatabase(database)
                            NotificationCenter.default.post(
                                name: .clipboardHistoryDidChange,
                                object: nil,
                                userInfo: ["changeType": ClipboardChangeType.itemMovedToTop(item, from: 0)]
                            )
                        } catch {
                            Logger.logError(error, message: "Failed to move item to top", category: Logger.clipboard)
                        }
                    }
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
                        name: .clipboardHistoryDidChange,
                        object: nil,
                        userInfo: ["changeType": ClipboardChangeType.itemMovedToTop(item, from: 0)]
                    )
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
                incrementCopyCountForReview()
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
        
        let now = Date.now
        
        if let lastCheck = lastPasteCheckTime, now.timeIntervalSince(lastCheck) > pasteTimeWindow {
            pasteDetectionCount = 0
        }
        
        pasteDetectionCount += 1
        lastPasteCheckTime = now
        
        Logger.log("Paste activity detected (count: \(pasteDetectionCount))", category: Logger.clipboard)
        
        // Show tip if threshold reached
        if pasteDetectionCount >= pasteThreshold {
            Logger.log("Paste threshold reached, showing shortcut tip", category: Logger.clipboard)
            NotificationCenter.default.post(name: .shouldShowShortcutTip, object: nil)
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
            let fileMetadata = createFileMetadata(for: fileURL, includeAttributes: false)
            return .file(fileURL, fileMetadata)
        }
        
        // 2. Check for URL objects (browsers often copy URLs as URL objects, not just text)
        if let urlObjects = pasteboard.readObjects(forClasses: [NSURL.self], options: [:]) as? [URL],
           let url = urlObjects.first,
           let scheme = url.scheme?.lowercased(),
           Self.knownURLSchemes.contains(scheme) || url.isFileURL {
            if url.isFileURL {
                let fileMetadata = createFileMetadata(for: url, includeAttributes: false)
                return .file(url, fileMetadata)
            } else {
                let metadata = createURLMetadata(for: url)
                return .url(url.absoluteString, metadata)
            }
        }
        
        // 3. Check for public.url pasteboard type (another way browsers provide URLs)
        if let urlString = pasteboard.string(forType: .init("public.url")),
           let url = URL(string: urlString),
           let scheme = url.scheme?.lowercased(),
           Self.knownURLSchemes.contains(scheme) || url.isFileURL {
            if url.isFileURL {
                let fileMetadata = createFileMetadata(for: url, includeAttributes: false)
                return .file(url, fileMetadata)
            } else {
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
        let trimmedText = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let hasFileExtension = hasKnownFileExtension(trimmedText)
        
        // If it looks like a filename, check if file exists or treat as plain text (not URL)
        if hasFileExtension {
            // Try to detect as file path first
            if let fileURL = detectFilePath(in: text) {
                let fileMetadata = createFileMetadata(for: fileURL, includeAttributes: false)
                return .file(fileURL, fileMetadata)
            }
            // If file doesn't exist but has extension, treat as plain text (not URL)
            // This prevents "meeting-notes-2024-11-02.txt" from being detected as URL
            return .text(text)
        }
        
        // 7. Check for file paths in text (file paths copied as plain text)
        // This handles cases where users copy file paths from terminal, text editors, etc.
        if let fileURL = detectFilePath(in: text) {
            let fileMetadata = createFileMetadata(for: fileURL, includeAttributes: false)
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
        // Check if text ends with a file extension
        let hasFileExtension = hasKnownFileExtension(trimmed)
        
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
            
            // Verify the file exists and is not a directory with one check.
            if let url = fileURL {
                var isDirectory: ObjCBool = false
                if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory), !isDirectory.boolValue {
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
    
    private static let knownURLSchemes: Set<String> = [
        "http", "https", "ftp", "ftps", "mailto", "tel", "ssh", "sftp"
    ]
    
    private func detectURL(in text: String) -> URL? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        
        // Only accept URLs with known schemes — URL(string:) is too permissive
        // (e.g. "ERROR:%20..." parses as scheme "ERROR")
        if let url = URL(string: trimmed),
           let scheme = url.scheme?.lowercased(),
           Self.knownURLSchemes.contains(scheme) {
            return url
        }
        
        let prefixPatterns = ["http://", "https://", "ftp://", "ftps://",
                              "mailto:", "tel:", "ssh://", "sftp://"]
        
        for pattern in prefixPatterns {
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
        let looksLikeFilename = hasKnownFileExtension(trimmed)
        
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
    
    private func createFileMetadata(for fileURL: URL, includeAttributes: Bool = false) -> FileMetadata {
        let fileName = fileURL.lastPathComponent
        var fileSize: Int64?
        var modificationDate: Date?
        var fileType: String?
        
        if includeAttributes {
            if let attributes = try? FileManager.default.attributesOfItem(atPath: fileURL.path) {
                if let size = attributes[.size] as? Int64 {
                    fileSize = size
                }
                if let modDate = attributes[.modificationDate] as? Date {
                    modificationDate = modDate
                }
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
        let clearCodePatterns = [
            text.contains("func ") && text.contains("("),
            text.contains("function ") && text.contains("{"),
            text.contains("class ") && (text.contains("{") || text.contains(":")),
            text.contains("def ") && text.contains(":"),
            text.contains("import ") && text.contains("from "),
            text.contains("<?php"),
            text.contains("SELECT ") && text.contains("FROM "),
        ]
        
        let codePatternCount = clearCodePatterns.count(where: { $0 })
        guard codePatternCount > 0 else {
            return false
        }
        
        let lineCount = text.count(where: { $0.isNewline }) + 1
        if lineCount < 3 {
            let hasKeywords = text.contains("func ") || text.contains("function ") || text.contains("class ") || text.contains("def ") || (text.contains("if") && (text.contains("return") || text.contains("break") || text.contains("continue") || text.contains("throw") || text.contains("=")))
            let hasStructure = (text.contains("{") && text.contains("}")) || (text.contains("(") && text.contains(")"))
            return hasKeywords && hasStructure && lineCount >= 2
        }
        
        let openBraceCount = text.count(where: { $0 == "{" })
        let closeBraceCount = text.count(where: { $0 == "}" })
        let openParenCount = text.count(where: { $0 == "(" })
        let closeParenCount = text.count(where: { $0 == ")" })
        
        let hasBalancedBrackets = openBraceCount == closeBraceCount && openBraceCount > 0
        let hasBalancedParens = openParenCount == closeParenCount && openParenCount > 0
        let hasIndentation = text.contains("\n    ") || text.contains("\n\t")
        
        let indicators = [hasBalancedBrackets, hasBalancedParens, hasIndentation]
        let indicatorCount = indicators.count(where: { $0 })
        
        return indicatorCount >= 2 || (indicatorCount >= 1 && codePatternCount >= 1)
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
        if let database {
            if case .image(let rawImageData) = item {
                guard let image = NSImage(data: rawImageData) else {
                    Logger.log("Failed to create NSImage from clipboard data", level: .warning, category: Logger.clipboard)
                    return
                }
                Task {
                    let size = self.maxImageSize
                    guard let compressedData = await Task.detached(priority: .userInitiated, operation: { [self] in
                        self.compressImage(image, maxSize: size)
                    }).value else {
                        Logger.log("Image too large or invalid, skipping", level: .warning, category: Logger.clipboard)
                        return
                    }
                    let processedItem = ClipboardItem.image(compressedData)
                    do {
                        let result = try await Task.detached(priority: .userInitiated, operation: {
                            try database.insertOrMoveToTop(processedItem)
                        }).value
                        await self.reloadFromDatabase(database)
                        self.postChangeNotification(result: result, item: processedItem)
                    } catch {
                        Logger.logError(error, message: "Failed to save image to database", category: Logger.clipboard)
                    }
                }
                return
            }
            
            Task {
                do {
                    let result = try await Task.detached(priority: .userInitiated, operation: {
                        try database.insertOrMoveToTop(item)
                    }).value
                    await self.reloadFromDatabase(database)
                    self.postChangeNotification(result: result, item: item)
                } catch {
                    Logger.logError(error, message: "Failed to save item to database", category: Logger.clipboard)
                }
            }
            return
        }
        
        // LEGACY: UserDefaults fallback
        if case .image(let rawImageData) = item {
            if let existingIndex = clipboardHistory.firstIndex(where: { existingItem in
                if case .image(let existingData) = existingItem {
                    return areImagesEqual(rawImageData, existingData)
                }
                return false
            }) {
                if existingIndex == 0 { return }
                let existingItem = clipboardHistory[existingIndex]
                clipboardHistory.remove(at: existingIndex)
                clipboardHistory.insert(existingItem, at: 0)
                saveHistory()
                Logger.log("Moving duplicate image from position \(existingIndex) to top", category: Logger.clipboard)
                NotificationCenter.default.post(name: .clipboardHistoryDidChange, object: nil, userInfo: ["changeType": ClipboardChangeType.itemMovedToTop(existingItem, from: existingIndex)])
                return
            }
            
            guard let image = NSImage(data: rawImageData) else {
                Logger.log("Failed to create NSImage from clipboard data", level: .warning, category: Logger.clipboard)
                return
            }
            Task {
                let size = self.maxImageSize
                guard let compressedData = await Task.detached(priority: .userInitiated, operation: { [self] in
                    self.compressImage(image, maxSize: size)
                }).value else {
                    Logger.log("Image too large or invalid, skipping", level: .warning, category: Logger.clipboard)
                    return
                }
                let processedItem = ClipboardItem.image(compressedData)
                self.clipboardHistory.insert(processedItem, at: 0)
                self.saveHistory()
                NotificationCenter.default.post(name: .clipboardHistoryDidChange, object: nil, userInfo: ["changeType": ClipboardChangeType.itemAdded(processedItem, at: 0)])
            }
            return
        }
        
        if let existingIndex = clipboardHistory.firstIndex(of: item) {
            if existingIndex == 0 { return }
            clipboardHistory.remove(at: existingIndex)
            clipboardHistory.insert(item, at: 0)
            saveHistory()
            Logger.log("Moving duplicate item from position \(existingIndex) to top", category: Logger.clipboard)
            NotificationCenter.default.post(name: .clipboardHistoryDidChange, object: nil, userInfo: ["changeType": ClipboardChangeType.itemMovedToTop(item, from: existingIndex)])
        } else {
            clipboardHistory.insert(item, at: 0)
            saveHistory()
            NotificationCenter.default.post(name: .clipboardHistoryDidChange, object: nil, userInfo: ["changeType": ClipboardChangeType.itemAdded(item, at: 0)])
        }
    }
    
    private func postChangeNotification(result: ItemInsertResult, item: ClipboardItem) {
        let changeType: ClipboardChangeType = switch result {
        case .inserted: .itemAdded(item, at: 0)
        case .movedToTop: .itemMovedToTop(item, from: -1)
        }
        NotificationCenter.default.post(name: .clipboardHistoryDidChange, object: nil, userInfo: ["changeType": changeType])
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
    
    private nonisolated func compressImage(_ image: NSImage, maxSize: CGFloat) -> Data? {
        guard let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            return nil
        }
        
        let ratio = min(maxSize / image.size.width, maxSize / image.size.height, 1.0)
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
    
    // MARK: - Collection Management
    
    func getCollections() -> [PinnedCollection] {
        collections
    }
    
    func getActiveCollection() -> PinnedCollection {
        collections.first(where: { $0.id == activeCollectionId }) ?? .defaultCollection
    }
    
    func setActiveCollection(id: String) {
        activeCollectionId = id
        guard let database else { return }
        Task {
            await reloadFromDatabase(database)
            NotificationCenter.default.post(name: .clipboardHistoryDidChange, object: nil, userInfo: ["changeType": ClipboardChangeType.fullRebuild])
        }
    }
    
    func createCollection(name: String) {
        guard let database else { return }
        Task {
            do {
                _ = try await Task.detached(priority: .userInitiated, operation: {
                    try database.createCollection(name: name)
                }).value
                await self.reloadFromDatabase(database)
                NotificationCenter.default.post(name: .clipboardHistoryDidChange, object: nil, userInfo: ["changeType": ClipboardChangeType.fullRebuild])
            } catch {
                Logger.logError(error, message: "Failed to create collection", category: Logger.clipboard)
            }
        }
    }
    
    func deleteCollection(id: String) {
        guard let database, id != "pinned" else { return }
        if activeCollectionId == id {
            activeCollectionId = "pinned"
        }
        Task {
            do {
                try await Task.detached(priority: .userInitiated, operation: {
                    try database.deleteCollection(id: id)
                }).value
                await self.reloadFromDatabase(database)
                NotificationCenter.default.post(name: .clipboardHistoryDidChange, object: nil, userInfo: ["changeType": ClipboardChangeType.fullRebuild])
            } catch {
                Logger.logError(error, message: "Failed to delete collection", category: Logger.clipboard)
            }
        }
    }
    
    func renameCollection(id: String, name: String) {
        guard let database, id != "pinned" else { return }
        Task {
            do {
                try await Task.detached(priority: .userInitiated, operation: {
                    try database.renameCollection(id: id, name: name)
                }).value
                await self.reloadFromDatabase(database)
                NotificationCenter.default.post(name: .clipboardHistoryDidChange, object: nil, userInfo: ["changeType": ClipboardChangeType.fullRebuild])
            } catch {
                Logger.logError(error, message: "Failed to rename collection", category: Logger.clipboard)
            }
        }
    }
    
    func moveItemToCollection(_ item: ClipboardItem, collectionId: String) {
        guard let database else { return }
        Task {
            do {
                try await Task.detached(priority: .userInitiated, operation: {
                    try database.moveItemToCollection(item, collectionId: collectionId)
                }).value
                await self.reloadFromDatabase(database)
                NotificationCenter.default.post(name: .clipboardHistoryDidChange, object: nil, userInfo: ["changeType": ClipboardChangeType.fullRebuild])
            } catch {
                Logger.logError(error, message: "Failed to move item to collection", category: Logger.clipboard)
            }
        }
    }
    
    func getPinnedItemsWithLabels() -> [(ClipboardItem, String?)] {
        return pinnedItems.map { ($0, pinLabels[$0]) }
    }
    
    func getPinLabel(for item: ClipboardItem) -> String? {
        return pinLabels[item]
    }
    
    func setPinLabel(for item: ClipboardItem, label: String?) {
        guard let database else { return }
        
        let cleanLabel = label?.trimmingCharacters(in: .whitespacesAndNewlines)
        
        if let cleanLabel, !cleanLabel.isEmpty {
            pinLabels[item] = cleanLabel
        } else {
            pinLabels.removeValue(forKey: item)
        }
        
        Task.detached(priority: .userInitiated, operation: {
            do {
                try database.updatePinLabel(item, label: cleanLabel)
            } catch {
                Logger.logError(error, message: "Failed to update pin label", category: Logger.clipboard)
            }
        })
    }
    
    func getUnpinnedHistory() -> [ClipboardItem] {
        // O(n) instead of O(n²) using Set lookup
        return clipboardHistory.filter { !pinnedSet.contains($0) }
    }
    
    func isPinned(_ item: ClipboardItem) -> Bool {
        // O(1) lookup instead of O(n)
        return pinnedSet.contains(item)
    }
    
    /// Get total count of unpinned items in database (includes items not yet loaded into memory)
    func getTotalUnpinnedCount() -> Int {
        guard let database = database else {
            return clipboardHistory.count
        }
        
        do {
            return try database.countUnpinnedItems()
        } catch {
            Logger.logError(error, message: "Failed to get total count", category: Logger.clipboard)
            return clipboardHistory.count
        }
    }
    
    /// Load more items from database into memory (for on-demand loading of older items)
    func loadMoreItemsFromDatabase(batchSize: Int? = nil) -> Int {
        guard let database = database else { return 0 }
        let effectiveBatchSize = max(1, batchSize ?? defaultLoadMoreBatchSize)
        let endTimer = Logger.startTiming("Load more from DB (batch: \(effectiveBatchSize))", category: Logger.clipboard)
        
        do {
            let currentCount = clipboardHistory.count
            let totalCount = try database.countUnpinnedItems()
            
            guard currentCount < totalCount else {
                Logger.log("All items already loaded", category: Logger.clipboard)
                endTimer()
                return 0
            }
            
            // Load next batch
            let newItems = try database.fetchUnpinnedItems(limit: effectiveBatchSize, offset: currentCount)
            clipboardHistory.append(contentsOf: newItems)
            
            Logger.log("Loaded \(newItems.count) more items from database, now have \(clipboardHistory.count) in memory", category: Logger.clipboard)
            endTimer()
            return newItems.count
        } catch {
            Logger.logError(error, message: "Failed to load more items", category: Logger.clipboard)
            endTimer()
            return 0
        }
    }
    
    /// Search entire database (not just loaded items)
    func searchDatabase(query: String, limit: Int = 1000) -> [ClipboardItem] {
        guard let database = database else {
            // Fallback to in-memory search
            Logger.log("Database not available, using in-memory search", category: Logger.clipboard)
            return searchInMemory(query: query)
        }
        
        guard !query.isEmpty else {
            return []
        }
        
        do {
            let results = try database.searchItems(query: query, limit: limit)
            Logger.log("Database search for '\(query)' found \(results.count) results", category: Logger.clipboard)
            return results
        } catch {
            Logger.logError(error, message: "Failed to search database", category: Logger.clipboard)
            // Fallback to in-memory search
            return searchInMemory(query: query)
        }
    }
    
    /// Get count of search results without loading all items
    func countSearchResults(query: String) -> Int {
        guard let database = database else {
            return searchInMemory(query: query).count
        }
        
        guard !query.isEmpty else {
            return 0
        }
        
        do {
            return try database.countSearchResults(query: query)
        } catch {
            Logger.logError(error, message: "Failed to count search results", category: Logger.clipboard)
            return searchInMemory(query: query).count
        }
    }
    
    /// Fallback in-memory search (used when database not available)
    private func searchInMemory(query: String) -> [ClipboardItem] {
        let allItems = pinnedItems + clipboardHistory
        
        return allItems.filter { item in
            switch item {
            case .text(let text):
                text.localizedStandardContains(query)
            case .url(let urlString, _):
                urlString.localizedStandardContains(query)
            case .file(let fileURL, _):
                fileURL.path.localizedStandardContains(query)
            case .code(let code, _):
                code.localizedStandardContains(query)
            default:
                false
            }
        }
    }
    
    func togglePin(_ item: ClipboardItem, completion: (() -> Void)? = nil) {
        if let database {
            let wasPinned = pinnedSet.contains(item)
            Task {
                do {
                    let collectionId = self.activeCollectionId
                    try await Task.detached(priority: .userInitiated, operation: {
                        try database.togglePin(item, collectionId: collectionId)
                    }).value
                    await self.reloadFromDatabase(database)
                    let changeType: ClipboardChangeType = wasPinned ? .itemUnpinned(item) : .itemPinned(item)
                    NotificationCenter.default.post(name: .clipboardHistoryDidChange, object: nil, userInfo: ["changeType": changeType])
                    completion?()
                } catch {
                    Logger.logError(error, message: "Failed to toggle pin in database", category: Logger.clipboard)
                    completion?()
                }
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
        completion?()
    }
    
    func deleteItem(_ item: ClipboardItem, completion: (() -> Void)? = nil) {
        if let database {
            Task {
                do {
                    try await Task.detached(priority: .userInitiated, operation: {
                        try database.deleteItem(item)
                    }).value
                    await self.reloadFromDatabase(database)
                    NotificationCenter.default.post(name: .clipboardHistoryDidChange, object: nil, userInfo: ["changeType": ClipboardChangeType.fullRebuild])
                    completion?()
                } catch {
                    Logger.logError(error, message: "Failed to delete item from database", category: Logger.clipboard)
                    completion?()
                }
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
        completion?()
    }
    
    func updateItem(_ oldItem: ClipboardItem, with newItem: ClipboardItem, completion: (() -> Void)? = nil) {
        if let database {
            let wasPinned = isPinned(oldItem)
            let savedLabel = pinLabels[oldItem]
            let currentCollectionId = activeCollectionId
            
            Task {
                do {
                    try await Task.detached(priority: .userInitiated, operation: {
                        let oldCollectionId = try database.getCollectionId(for: oldItem)
                        try database.deleteItem(oldItem)
                        _ = try database.insertOrMoveToTop(newItem)
                        if wasPinned {
                            let collectionId = oldCollectionId ?? currentCollectionId
                            try database.togglePin(newItem, collectionId: collectionId)
                            if let savedLabel {
                                try database.updatePinLabel(newItem, label: savedLabel)
                            }
                        }
                    }).value
                    await self.reloadFromDatabase(database)
                    NotificationCenter.default.post(name: .clipboardHistoryDidChange, object: nil, userInfo: ["changeType": ClipboardChangeType.fullRebuild])
                    completion?()
                } catch {
                    Logger.logError(error, message: "Failed to update item in database", category: Logger.clipboard)
                    completion?()
                }
            }
            return
        }
        
        // Fallback: in-memory update (shouldn't normally reach here)
        if let index = clipboardHistory.firstIndex(of: oldItem) {
            clipboardHistory.remove(at: index)
            clipboardHistory.insert(newItem, at: index)
        } else if let index = pinnedItems.firstIndex(of: oldItem) {
            let savedLabel = pinLabels[oldItem]
            pinnedItems.remove(at: index)
            pinnedSet.remove(oldItem)
            pinLabels.removeValue(forKey: oldItem)
            pinnedItems.insert(newItem, at: index)
            pinnedSet.insert(newItem)
            if let savedLabel { pinLabels[newItem] = savedLabel }
            savePinned()
        }
        
        NotificationCenter.default.post(
            name: .clipboardHistoryDidChange,
            object: nil,
            userInfo: ["changeType": ClipboardChangeType.fullRebuild]
        )
        completion?()
    }
    
    func clearHistory(completion: (() -> Void)? = nil) {
        if let database {
            Task {
                do {
                    try await Task.detached(priority: .userInitiated, operation: {
                        try database.clearAllHistory()
                        if database.needsOptimization() {
                            try database.optimize()
                            Logger.log("Database optimized after clearing", category: Logger.clipboard)
                        }
                    }).value
                    await self.reloadFromDatabase(database)
                    NotificationCenter.default.post(name: .clipboardHistoryDidChange, object: nil, userInfo: ["changeType": ClipboardChangeType.fullRebuild])
                    completion?()
                } catch {
                    Logger.logError(error, message: "Failed to clear history from database", category: Logger.clipboard)
                    completion?()
                }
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
        completion?()
    }

    func getImageItemCount() -> Int {
        if let database {
            do {
                return try database.countImageItems()
            } catch {
                Logger.logError(error, message: "Failed to count image items", category: Logger.clipboard)
            }
        }

        let historyImageCount = clipboardHistory.count(where: { if case .image = $0 { true } else { false } })
        let pinnedImageCount = pinnedItems.count(where: { if case .image = $0 { true } else { false } })
        return historyImageCount + pinnedImageCount
    }

    func deleteAllImages(completion: ((Int) -> Void)? = nil) {
        if let database {
            Task {
                do {
                    let deletedCount = try await Task.detached(priority: .userInitiated, operation: {
                        let count = try database.deleteAllImages()
                        if count > 0, database.needsOptimization() {
                            try database.optimize()
                            Logger.log("Database optimized after deleting images", category: Logger.clipboard)
                        }
                        return count
                    }).value
                    guard deletedCount > 0 else {
                        completion?(0)
                        return
                    }
                    await self.reloadFromDatabase(database)
                    NotificationCenter.default.post(name: .clipboardHistoryDidChange, object: nil, userInfo: ["changeType": ClipboardChangeType.fullRebuild])
                    completion?(deletedCount)
                } catch {
                    Logger.logError(error, message: "Failed to delete all images from database", category: Logger.clipboard)
                    completion?(0)
                }
            }
            return
        }

        // Legacy fallback
        let beforeHistory = clipboardHistory.count
        let beforePinned = pinnedItems.count

        clipboardHistory.removeAll { item in
            if case .image = item { return true }
            return false
        }

        pinnedItems.removeAll { item in
            if case .image = item { return true }
            return false
        }

        pinnedSet = Set(pinnedItems)
        saveHistory()
        savePinned()

        let deletedCount = (beforeHistory - clipboardHistory.count) + (beforePinned - pinnedItems.count)
        if deletedCount > 0 {
            NotificationCenter.default.post(
                name: .clipboardHistoryDidChange,
                object: nil,
                userInfo: ["changeType": ClipboardChangeType.fullRebuild]
            )
        }
        completion?(deletedCount)
    }
    
    // MARK: - Privacy and Data Management
    
    func handlePrivacyDataDeletion() throws {
        Logger.log("Handling privacy data deletion", category: Logger.clipboard)
        
        // Stop monitoring temporarily
        stopMonitoringClipboard()
        
        do {
            // Clear database if using SQLite
            if let database {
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
            startMonitoringClipboard()
            throw error
        }
    }
    
    // MARK: - Review Prompt
    
    private func incrementCopyCountForReview() {
        let count = UserDefaults.standard.integer(forKey: Self.reviewCopyCountKey) + 1
        UserDefaults.standard.set(count, forKey: Self.reviewCopyCountKey)
        
        if count == Self.reviewCopyThreshold {
            (NSApp.delegate as? AppDelegate)?.requestReviewIfAppropriate()
        }
    }
}
