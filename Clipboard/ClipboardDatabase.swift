import Foundation
import SQLite3
import CryptoKit

/// SQLite database manager for clipboard storage
/// Handles unlimited storage of clipboard items without UserDefaults 4MB limit
final class ClipboardDatabase {
    private var db: OpaquePointer?
    private let databasePath: String
    
    // SQLITE_TRANSIENT constant for Swift
    private let SQLITE_TRANSIENT = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
    
    // Helper to calculate SHA256 hash for data (for duplicate detection)
    private func calculateHash(for data: Data) -> String {
        let hash = SHA256.hash(data: data)
        return hash.compactMap { String(format: "%02x", $0) }.joined()
    }
    
    init() throws {
        // Store database in Application Support directory
        let fileManager = FileManager.default
        let appSupport = try fileManager.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )
        
        let appDirectory = appSupport.appendingPathComponent("Jerome.Clipboard", isDirectory: true)
        try fileManager.createDirectory(at: appDirectory, withIntermediateDirectories: true)
        
        databasePath = appDirectory.appendingPathComponent("clipboard.db").path
        
        Logger.log("Database path: \(databasePath)", category: Logger.clipboard)
        
        // Open database
        if sqlite3_open(databasePath, &db) != SQLITE_OK {
            throw DatabaseError.cannotOpenDatabase
        }
        
        // Create tables if they don't exist
        try createTables()
        
        // Run migrations for schema updates
        try runMigrations()
        
        Logger.log("SQLite database initialized successfully", category: Logger.clipboard)
    }
    
    deinit {
        sqlite3_close(db)
    }
    
    private func createTables() throws {
        let createTableSQL = """
        CREATE TABLE IF NOT EXISTS clipboard_items (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            item_type TEXT NOT NULL,
            content_text TEXT,
            content_data BLOB,
            url TEXT,
            file_path TEXT,
            metadata TEXT,
            timestamp REAL NOT NULL,
            is_pinned INTEGER NOT NULL DEFAULT 0,
            pin_order INTEGER,
            UNIQUE(item_type, content_text, url, file_path)
        );
        
        CREATE INDEX IF NOT EXISTS idx_timestamp ON clipboard_items(timestamp DESC);
        CREATE INDEX IF NOT EXISTS idx_pinned ON clipboard_items(is_pinned, pin_order);
        CREATE INDEX IF NOT EXISTS idx_type ON clipboard_items(item_type);
        """
        
        if sqlite3_exec(db, createTableSQL, nil, nil, nil) != SQLITE_OK {
            let errorMessage = String(cString: sqlite3_errmsg(db))
            Logger.log("Error creating tables: \(errorMessage)", level: .error, category: Logger.clipboard)
            throw DatabaseError.cannotCreateTable
        }
    }
    
    private func runMigrations() throws {
        // Migration 1: Add content_hash column for duplicate detection
        if !columnExists(table: "clipboard_items", column: "content_hash") {
            Logger.log("Running migration: Adding content_hash column", category: Logger.clipboard)
            let alterSQL = "ALTER TABLE clipboard_items ADD COLUMN content_hash TEXT"
            
            if sqlite3_exec(db, alterSQL, nil, nil, nil) != SQLITE_OK {
                let errorMessage = String(cString: sqlite3_errmsg(db))
                Logger.log("Error adding content_hash column: \(errorMessage)", level: .error, category: Logger.clipboard)
                throw DatabaseError.cannotCreateTable
            }
            
            // Create index for content_hash
            let indexSQL = "CREATE INDEX IF NOT EXISTS idx_content_hash ON clipboard_items(content_hash)"
            if sqlite3_exec(db, indexSQL, nil, nil, nil) != SQLITE_OK {
                Logger.log("Warning: Could not create index on content_hash", level: .warning, category: Logger.clipboard)
            }
            
            Logger.log("Migration completed: content_hash column added", category: Logger.clipboard)
        }
        
        // Migration 2: Calculate hashes for existing images and rich text
        try populateExistingHashes()
    }
    
    private func populateExistingHashes() throws {
        Logger.log("Checking for items without hashes...", category: Logger.clipboard)
        
        // Get all images and rich text items without hashes
        let selectSQL = """
        SELECT id, item_type, content_data FROM clipboard_items 
        WHERE (item_type = 'image' OR item_type = 'richText') 
        AND (content_hash IS NULL OR content_hash = '')
        """
        
        var selectStatement: OpaquePointer?
        defer { sqlite3_finalize(selectStatement) }
        
        guard sqlite3_prepare_v2(db, selectSQL, -1, &selectStatement, nil) == SQLITE_OK else {
            return // If this fails, it's not critical - new items will have hashes
        }
        
        var itemsToUpdate: [(id: Int64, hash: String)] = []
        
        while sqlite3_step(selectStatement) == SQLITE_ROW {
            let itemId = sqlite3_column_int64(selectStatement, 0)
            
            if let blobPointer = sqlite3_column_blob(selectStatement, 2) {
                let blobSize = Int(sqlite3_column_bytes(selectStatement, 2))
                let data = Data(bytes: blobPointer, count: blobSize)
                let hash = calculateHash(for: data)
                itemsToUpdate.append((id: itemId, hash: hash))
            }
        }
        
        // Update hashes
        if !itemsToUpdate.isEmpty {
            Logger.log("Calculating hashes for \(itemsToUpdate.count) existing items...", category: Logger.clipboard)
            
            let updateSQL = "UPDATE clipboard_items SET content_hash = ? WHERE id = ?"
            var updateStatement: OpaquePointer?
            defer { sqlite3_finalize(updateStatement) }
            
            guard sqlite3_prepare_v2(db, updateSQL, -1, &updateStatement, nil) == SQLITE_OK else {
                return
            }
            
            for item in itemsToUpdate {
                sqlite3_bind_text(updateStatement, 1, item.hash, -1, SQLITE_TRANSIENT)
                sqlite3_bind_int64(updateStatement, 2, item.id)
                
                if sqlite3_step(updateStatement) == SQLITE_DONE {
                    sqlite3_reset(updateStatement)
                } else {
                    sqlite3_reset(updateStatement)
                }
            }
            
            Logger.log("Hash calculation complete for existing items", category: Logger.clipboard)
        }
    }
    
    private func columnExists(table: String, column: String) -> Bool {
        let sql = "PRAGMA table_info(\(table))"
        var statement: OpaquePointer?
        defer { sqlite3_finalize(statement) }
        
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else {
            return false
        }
        
        while sqlite3_step(statement) == SQLITE_ROW {
            if let namePointer = sqlite3_column_text(statement, 1) {
                let columnName = String(cString: namePointer)
                if columnName == column {
                    return true
                }
            }
        }
        
        return false
    }
    
    // MARK: - Insert/Update Operations
    
    func insertOrMoveToTop(_ item: ClipboardItem) throws -> ItemInsertResult {
        // Check if item already exists
        if let existingId = try findExistingItem(item) {
            // Update timestamp to move to top
            let updateSQL = "UPDATE clipboard_items SET timestamp = ? WHERE id = ?"
            var statement: OpaquePointer?
            
            defer { sqlite3_finalize(statement) }
            
            if sqlite3_prepare_v2(db, updateSQL, -1, &statement, nil) != SQLITE_OK {
                throw DatabaseError.prepareFailed
            }
            
            sqlite3_bind_double(statement, 1, Date().timeIntervalSince1970)
            sqlite3_bind_int64(statement, 2, existingId)
            
            if sqlite3_step(statement) != SQLITE_DONE {
                throw DatabaseError.updateFailed
            }
            
            return .movedToTop(existingId)
        }
        
        // Insert new item
        let insertSQL = """
        INSERT INTO clipboard_items 
        (item_type, content_text, content_data, content_hash, url, file_path, metadata, timestamp, is_pinned)
        VALUES (?, ?, ?, ?, ?, ?, ?, ?, 0)
        """
        
        var statement: OpaquePointer?
        defer { sqlite3_finalize(statement) }
        
        if sqlite3_prepare_v2(db, insertSQL, -1, &statement, nil) != SQLITE_OK {
            throw DatabaseError.prepareFailed
        }
        
        try bindClipboardItem(item, to: statement)
        sqlite3_bind_double(statement, 8, Date().timeIntervalSince1970)
        
        if sqlite3_step(statement) != SQLITE_DONE {
            let errorMessage = String(cString: sqlite3_errmsg(db))
            Logger.log("Error inserting item: \(errorMessage)", level: .error, category: Logger.clipboard)
            throw DatabaseError.insertFailed
        }
        
        let newId = sqlite3_last_insert_rowid(db)
        return .inserted(newId)
    }
    
    private func bindClipboardItem(_ item: ClipboardItem, to statement: OpaquePointer?) throws {
        switch item {
        case .text(let text):
            sqlite3_bind_text(statement, 1, "text", -1, SQLITE_TRANSIENT)
            sqlite3_bind_text(statement, 2, text, -1, SQLITE_TRANSIENT)
            sqlite3_bind_null(statement, 3)
            sqlite3_bind_null(statement, 4) // content_hash
            sqlite3_bind_null(statement, 5)
            sqlite3_bind_null(statement, 6)
            sqlite3_bind_null(statement, 7)
            
        case .image(let data):
            sqlite3_bind_text(statement, 1, "image", -1, SQLITE_TRANSIENT)
            sqlite3_bind_null(statement, 2)
            data.withUnsafeBytes { rawBuffer in
                let pointer = rawBuffer.baseAddress
                sqlite3_bind_blob(statement, 3, pointer, Int32(data.count), SQLITE_TRANSIENT)
            }
            // Calculate and bind hash for duplicate detection
            let hash = calculateHash(for: data)
            sqlite3_bind_text(statement, 4, hash, -1, SQLITE_TRANSIENT)
            sqlite3_bind_null(statement, 5)
            sqlite3_bind_null(statement, 6)
            sqlite3_bind_null(statement, 7)
            
        case .url(let urlString, let metadata):
            sqlite3_bind_text(statement, 1, "url", -1, SQLITE_TRANSIENT)
            sqlite3_bind_null(statement, 2)
            sqlite3_bind_null(statement, 3)
            sqlite3_bind_null(statement, 4) // content_hash
            sqlite3_bind_text(statement, 5, urlString, -1, SQLITE_TRANSIENT)
            sqlite3_bind_null(statement, 6)
            if let metadata = metadata, let metadataJSON = try? JSONEncoder().encode(metadata) {
                let metadataString = String(data: metadataJSON, encoding: .utf8)
                sqlite3_bind_text(statement, 7, metadataString, -1, SQLITE_TRANSIENT)
            } else {
                sqlite3_bind_null(statement, 7)
            }
            
        case .file(let fileURL, let metadata):
            sqlite3_bind_text(statement, 1, "file", -1, SQLITE_TRANSIENT)
            sqlite3_bind_null(statement, 2)
            sqlite3_bind_null(statement, 3)
            sqlite3_bind_null(statement, 4) // content_hash
            sqlite3_bind_null(statement, 5)
            sqlite3_bind_text(statement, 6, fileURL.path, -1, SQLITE_TRANSIENT)
            if let metadataJSON = try? JSONEncoder().encode(metadata) {
                let metadataString = String(data: metadataJSON, encoding: .utf8)
                sqlite3_bind_text(statement, 7, metadataString, -1, SQLITE_TRANSIENT)
            } else {
                sqlite3_bind_null(statement, 7)
            }
            
        case .richText(let data):
            sqlite3_bind_text(statement, 1, "richText", -1, SQLITE_TRANSIENT)
            sqlite3_bind_null(statement, 2)
            data.withUnsafeBytes { rawBuffer in
                let pointer = rawBuffer.baseAddress
                sqlite3_bind_blob(statement, 3, pointer, Int32(data.count), SQLITE_TRANSIENT)
            }
            // Calculate and bind hash for duplicate detection
            let hash = calculateHash(for: data)
            sqlite3_bind_text(statement, 4, hash, -1, SQLITE_TRANSIENT)
            sqlite3_bind_null(statement, 5)
            sqlite3_bind_null(statement, 6)
            sqlite3_bind_null(statement, 7)
            
        case .code(let code, let metadata):
            sqlite3_bind_text(statement, 1, "code", -1, SQLITE_TRANSIENT)
            sqlite3_bind_text(statement, 2, code, -1, SQLITE_TRANSIENT)
            sqlite3_bind_null(statement, 3)
            sqlite3_bind_null(statement, 4) // content_hash
            sqlite3_bind_null(statement, 5)
            sqlite3_bind_null(statement, 6)
            if let metadata = metadata, let metadataJSON = try? JSONEncoder().encode(metadata) {
                let metadataString = String(data: metadataJSON, encoding: .utf8)
                sqlite3_bind_text(statement, 7, metadataString, -1, SQLITE_TRANSIENT)
            } else {
                sqlite3_bind_null(statement, 7)
            }
        }
    }
    
    private func findExistingItem(_ item: ClipboardItem) throws -> Int64? {
        var sql: String = ""
        var compareValue: String? = nil
        
        switch item {
        case .text(let text):
            sql = "SELECT id FROM clipboard_items WHERE item_type = 'text' AND content_text = ? LIMIT 1"
            compareValue = text
        case .url(let urlString, _):
            sql = "SELECT id FROM clipboard_items WHERE item_type = 'url' AND url = ? LIMIT 1"
            compareValue = urlString
        case .file(let fileURL, _):
            sql = "SELECT id FROM clipboard_items WHERE item_type = 'file' AND file_path = ? LIMIT 1"
            compareValue = fileURL.path
        case .code(let code, _):
            sql = "SELECT id FROM clipboard_items WHERE item_type = 'code' AND content_text = ? LIMIT 1"
            compareValue = code
        case .image(let imageData):
            // For images, compare by content hash (fast and reliable)
            let hash = calculateHash(for: imageData)
            sql = "SELECT id FROM clipboard_items WHERE item_type = 'image' AND content_hash = ? LIMIT 1"
            compareValue = hash
        case .richText(let rtfData):
            // For rich text, compare by content hash
            let hash = calculateHash(for: rtfData)
            sql = "SELECT id FROM clipboard_items WHERE item_type = 'richText' AND content_hash = ? LIMIT 1"
            compareValue = hash
        }
        
        var statement: OpaquePointer?
        defer { sqlite3_finalize(statement) }
        
        if sqlite3_prepare_v2(db, sql, -1, &statement, nil) != SQLITE_OK {
            return nil
        }
        
        if let value = compareValue {
            sqlite3_bind_text(statement, 1, value, -1, SQLITE_TRANSIENT)
        }
        
        if sqlite3_step(statement) == SQLITE_ROW {
            return sqlite3_column_int64(statement, 0)
        }
        
        return nil
    }
    
    // MARK: - Query Operations
    
    func fetchUnpinnedItems(limit: Int, offset: Int) throws -> [ClipboardItem] {
        let sql = """
        SELECT item_type, content_text, content_data, url, file_path, metadata
        FROM clipboard_items
        WHERE is_pinned = 0
        ORDER BY timestamp DESC
        LIMIT ? OFFSET ?
        """
        
        return try executeQuery(sql: sql, limit: limit, offset: offset)
    }
    
    func fetchPinnedItems() throws -> [ClipboardItem] {
        let sql = """
        SELECT item_type, content_text, content_data, url, file_path, metadata
        FROM clipboard_items
        WHERE is_pinned = 1
        ORDER BY pin_order ASC, timestamp DESC
        """
        
        return try executeQuery(sql: sql)
    }
    
    func fetchAllItems(limit: Int? = nil, offset: Int? = nil) throws -> [ClipboardItem] {
        var sql = """
        SELECT item_type, content_text, content_data, url, file_path, metadata
        FROM clipboard_items
        ORDER BY is_pinned DESC, timestamp DESC
        """
        
        if let limit = limit {
            sql += " LIMIT \(limit)"
            if let offset = offset {
                sql += " OFFSET \(offset)"
            }
        }
        
        return try executeQuery(sql: sql)
    }
    
    func countUnpinnedItems() throws -> Int {
        let sql = "SELECT COUNT(*) FROM clipboard_items WHERE is_pinned = 0"
        
        var statement: OpaquePointer?
        defer { sqlite3_finalize(statement) }
        
        if sqlite3_prepare_v2(db, sql, -1, &statement, nil) != SQLITE_OK {
            throw DatabaseError.queryFailed
        }
        
        if sqlite3_step(statement) == SQLITE_ROW {
            return Int(sqlite3_column_int(statement, 0))
        }
        
        return 0
    }
    
    private func executeQuery(sql: String, limit: Int? = nil, offset: Int? = nil) throws -> [ClipboardItem] {
        var statement: OpaquePointer?
        defer { sqlite3_finalize(statement) }
        
        if sqlite3_prepare_v2(db, sql, -1, &statement, nil) != SQLITE_OK {
            throw DatabaseError.queryFailed
        }
        
        // Bind limit and offset if provided
        var bindIndex: Int32 = 1
        if let limit = limit {
            sqlite3_bind_int(statement, bindIndex, Int32(limit))
            bindIndex += 1
        }
        if let offset = offset {
            sqlite3_bind_int(statement, bindIndex, Int32(offset))
        }
        
        var items: [ClipboardItem] = []
        
        while sqlite3_step(statement) == SQLITE_ROW {
            if let item = parseClipboardItem(from: statement) {
                items.append(item)
            }
        }
        
        return items
    }
    
    private func parseClipboardItem(from statement: OpaquePointer?) -> ClipboardItem? {
        guard let typePointer = sqlite3_column_text(statement, 0) else { return nil }
        let itemType = String(cString: typePointer)
        
        switch itemType {
        case "text":
            if let textPointer = sqlite3_column_text(statement, 1) {
                let text = String(cString: textPointer)
                return .text(text)
            }
            
        case "image":
            if let blobPointer = sqlite3_column_blob(statement, 2) {
                let blobSize = sqlite3_column_bytes(statement, 2)
                let data = Data(bytes: blobPointer, count: Int(blobSize))
                return .image(data)
            }
            
        case "url":
            if let urlPointer = sqlite3_column_text(statement, 3) {
                let urlString = String(cString: urlPointer)
                var metadata: URLMetadata? = nil
                if let metadataPointer = sqlite3_column_text(statement, 5) {
                    let metadataString = String(cString: metadataPointer)
                    if let metadataData = metadataString.data(using: .utf8) {
                        metadata = try? JSONDecoder().decode(URLMetadata.self, from: metadataData)
                    }
                }
                return .url(urlString, metadata)
            }
            
        case "file":
            if let filePathPointer = sqlite3_column_text(statement, 4) {
                let filePath = String(cString: filePathPointer)
                let fileURL = URL(fileURLWithPath: filePath)
                var metadata: FileMetadata?
                if let metadataPointer = sqlite3_column_text(statement, 5) {
                    let metadataString = String(cString: metadataPointer)
                    if let metadataData = metadataString.data(using: .utf8) {
                        metadata = try? JSONDecoder().decode(FileMetadata.self, from: metadataData)
                    }
                }
                // If no metadata, create default
                if metadata == nil {
                    metadata = FileMetadata(fileName: fileURL.lastPathComponent)
                }
                return .file(fileURL, metadata!)
            }
            
        case "richText":
            if let blobPointer = sqlite3_column_blob(statement, 2) {
                let blobSize = sqlite3_column_bytes(statement, 2)
                let data = Data(bytes: blobPointer, count: Int(blobSize))
                return .richText(data)
            }
            
        case "code":
            if let codePointer = sqlite3_column_text(statement, 1) {
                let code = String(cString: codePointer)
                var metadata: CodeMetadata? = nil
                if let metadataPointer = sqlite3_column_text(statement, 5) {
                    let metadataString = String(cString: metadataPointer)
                    if let metadataData = metadataString.data(using: .utf8) {
                        metadata = try? JSONDecoder().decode(CodeMetadata.self, from: metadataData)
                    }
                }
                return .code(code, metadata)
            }
            
        default:
            break
        }
        
        return nil
    }
    
    // MARK: - Pin/Unpin Operations
    
    func togglePin(_ item: ClipboardItem) throws {
        // Find the item first
        guard let itemId = try findExistingItem(item) else {
            throw DatabaseError.itemNotFound
        }
        
        // Check current pin status
        let checkSQL = "SELECT is_pinned FROM clipboard_items WHERE id = ?"
        var checkStatement: OpaquePointer?
        defer { sqlite3_finalize(checkStatement) }
        
        if sqlite3_prepare_v2(db, checkSQL, -1, &checkStatement, nil) != SQLITE_OK {
            throw DatabaseError.queryFailed
        }
        
        sqlite3_bind_int64(checkStatement, 1, itemId)
        
        var isPinned = false
        if sqlite3_step(checkStatement) == SQLITE_ROW {
            isPinned = sqlite3_column_int(checkStatement, 0) == 1
        }
        
        // Toggle pin status
        let updateSQL: String
        if isPinned {
            // Unpinning - update timestamp to move to top of history
            updateSQL = "UPDATE clipboard_items SET is_pinned = 0, pin_order = NULL, timestamp = ? WHERE id = ?"
        } else {
            // Pinning - set pin_order to current timestamp for ordering
            updateSQL = "UPDATE clipboard_items SET is_pinned = 1, pin_order = ? WHERE id = ?"
        }
        
        var updateStatement: OpaquePointer?
        defer { sqlite3_finalize(updateStatement) }
        
        if sqlite3_prepare_v2(db, updateSQL, -1, &updateStatement, nil) != SQLITE_OK {
            throw DatabaseError.updateFailed
        }
        
        if isPinned {
            // Unpinning - set new timestamp to appear at top
            sqlite3_bind_double(updateStatement, 1, Date().timeIntervalSince1970)
            sqlite3_bind_int64(updateStatement, 2, itemId)
        } else {
            // Pinning
            sqlite3_bind_double(updateStatement, 1, Date().timeIntervalSince1970)
            sqlite3_bind_int64(updateStatement, 2, itemId)
        }
        
        if sqlite3_step(updateStatement) != SQLITE_DONE {
            throw DatabaseError.updateFailed
        }
    }
    
    // MARK: - Delete Operations
    
    func deleteItem(_ item: ClipboardItem) throws {
        guard let itemId = try findExistingItem(item) else {
            return // Item doesn't exist, nothing to delete
        }
        
        let deleteSQL = "DELETE FROM clipboard_items WHERE id = ?"
        var statement: OpaquePointer?
        defer { sqlite3_finalize(statement) }
        
        if sqlite3_prepare_v2(db, deleteSQL, -1, &statement, nil) != SQLITE_OK {
            throw DatabaseError.prepareFailed
        }
        
        sqlite3_bind_int64(statement, 1, itemId)
        
        if sqlite3_step(statement) != SQLITE_DONE {
            throw DatabaseError.deleteFailed
        }
    }
    
    func clearAllHistory() throws {
        let deleteSQL = "DELETE FROM clipboard_items WHERE is_pinned = 0"
        
        if sqlite3_exec(db, deleteSQL, nil, nil, nil) != SQLITE_OK {
            throw DatabaseError.deleteFailed
        }
    }
    
    func clearAllData() throws {
        let deleteSQL = "DELETE FROM clipboard_items"
        
        if sqlite3_exec(db, deleteSQL, nil, nil, nil) != SQLITE_OK {
            throw DatabaseError.deleteFailed
        }
    }
    
    // MARK: - Search Operations
    
    func searchItems(query: String) throws -> [ClipboardItem] {
        let searchPattern = "%\(query)%"
        let sql = """
        SELECT item_type, content_text, content_data, url, file_path, metadata
        FROM clipboard_items
        WHERE content_text LIKE ? OR url LIKE ? OR file_path LIKE ?
        ORDER BY is_pinned DESC, timestamp DESC
        """
        
        var statement: OpaquePointer?
        defer { sqlite3_finalize(statement) }
        
        if sqlite3_prepare_v2(db, sql, -1, &statement, nil) != SQLITE_OK {
            throw DatabaseError.queryFailed
        }
        
        sqlite3_bind_text(statement, 1, searchPattern, -1, SQLITE_TRANSIENT)
        sqlite3_bind_text(statement, 2, searchPattern, -1, SQLITE_TRANSIENT)
        sqlite3_bind_text(statement, 3, searchPattern, -1, SQLITE_TRANSIENT)
        
        var items: [ClipboardItem] = []
        
        while sqlite3_step(statement) == SQLITE_ROW {
            if let item = parseClipboardItem(from: statement) {
                items.append(item)
            }
        }
        
        return items
    }
}

// MARK: - Result Types

enum ItemInsertResult {
    case inserted(Int64)
    case movedToTop(Int64)
}

// MARK: - Error Types

enum DatabaseError: Error {
    case cannotOpenDatabase
    case cannotCreateTable
    case prepareFailed
    case insertFailed
    case updateFailed
    case deleteFailed
    case queryFailed
    case itemNotFound
}

