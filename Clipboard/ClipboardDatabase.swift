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
        return Data(hash).map { String($0, radix: 16, uppercase: false).padding(toLength: 2, withPad: "0", startingAt: 0) }.joined()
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
        
        // Open database with FULLMUTEX so one connection is safe across threads.
        let openFlags = SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX
        if sqlite3_open_v2(databasePath, &db, openFlags, nil) != SQLITE_OK {
            throw DatabaseError.cannotOpenDatabase
        }
        
        // Enable performance optimizations
        try enableOptimizations()
        
        // Create tables if they don't exist
        try createTables()
        
        // Run migrations for schema updates
        try runMigrations()
        
        Logger.log("SQLite database initialized successfully", category: Logger.clipboard)
    }
    
    deinit {
        sqlite3_close(db)
    }
    
    private func enableOptimizations() throws {
        // Enable WAL mode for better concurrency and performance
        // WAL allows readers and writers to work simultaneously
        if sqlite3_exec(db, "PRAGMA journal_mode=WAL;", nil, nil, nil) != SQLITE_OK {
            Logger.log("Failed to enable WAL mode", level: .warning, category: Logger.clipboard)
        } else {
            Logger.log("WAL mode enabled for database", category: Logger.clipboard)
        }
        
        // Set synchronous to NORMAL for better performance (still safe with WAL)
        // FULL is overkill for most use cases and much slower
        if sqlite3_exec(db, "PRAGMA synchronous=NORMAL;", nil, nil, nil) != SQLITE_OK {
            Logger.log("Failed to set synchronous mode", level: .warning, category: Logger.clipboard)
        }
        
        // Increase cache size to 10MB (default is ~2MB)
        // More cache = fewer disk reads for frequently accessed data
        if sqlite3_exec(db, "PRAGMA cache_size=-10000;", nil, nil, nil) != SQLITE_OK {
            Logger.log("Failed to set cache size", level: .warning, category: Logger.clipboard)
        }
        
        // Enable memory-mapped I/O for faster reads (256MB limit)
        if sqlite3_exec(db, "PRAGMA mmap_size=268435456;", nil, nil, nil) != SQLITE_OK {
            Logger.log("Failed to enable mmap", level: .warning, category: Logger.clipboard)
        }
        
        // Set temp store to memory for faster temporary operations
        if sqlite3_exec(db, "PRAGMA temp_store=MEMORY;", nil, nil, nil) != SQLITE_OK {
            Logger.log("Failed to set temp store", level: .warning, category: Logger.clipboard)
        }
        
        Logger.log("Database performance optimizations applied", category: Logger.clipboard)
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
        
        CREATE TABLE IF NOT EXISTS collections (
            id TEXT PRIMARY KEY,
            name TEXT NOT NULL,
            sort_order INTEGER NOT NULL DEFAULT 0
        );
        
        CREATE INDEX IF NOT EXISTS idx_timestamp ON clipboard_items(timestamp DESC);
        CREATE INDEX IF NOT EXISTS idx_pinned ON clipboard_items(is_pinned, pin_order);
        CREATE INDEX IF NOT EXISTS idx_type ON clipboard_items(item_type);
        CREATE INDEX IF NOT EXISTS idx_unpinned_timestamp ON clipboard_items(is_pinned, timestamp DESC);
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
        
        // Migration 3: Add pin_label column for annotating pinned items
        if !columnExists(table: "clipboard_items", column: "pin_label") {
            Logger.log("Running migration: Adding pin_label column", category: Logger.clipboard)
            let alterSQL = "ALTER TABLE clipboard_items ADD COLUMN pin_label TEXT"
            
            if sqlite3_exec(db, alterSQL, nil, nil, nil) != SQLITE_OK {
                let errorMessage = String(cString: sqlite3_errmsg(db))
                Logger.log("Error adding pin_label column: \(errorMessage)", level: .error, category: Logger.clipboard)
                throw DatabaseError.cannotCreateTable
            }
            
            Logger.log("Migration completed: pin_label column added", category: Logger.clipboard)
        }
        
        // Migration 4: Add collection_id column and seed default collection
        if !columnExists(table: "clipboard_items", column: "collection_id") {
            Logger.log("Running migration: Adding collection_id column and collections table", category: Logger.clipboard)
            
            let alterSQL = "ALTER TABLE clipboard_items ADD COLUMN collection_id TEXT"
            if sqlite3_exec(db, alterSQL, nil, nil, nil) != SQLITE_OK {
                let errorMessage = String(cString: sqlite3_errmsg(db))
                Logger.log("Error adding collection_id column: \(errorMessage)", level: .error, category: Logger.clipboard)
                throw DatabaseError.cannotCreateTable
            }
            
            let indexSQL = "CREATE INDEX IF NOT EXISTS idx_collection ON clipboard_items(collection_id)"
            sqlite3_exec(db, indexSQL, nil, nil, nil)
            
            // Assign existing pinned items to the default "pinned" collection
            let updateSQL = "UPDATE clipboard_items SET collection_id = 'pinned' WHERE is_pinned = 1 AND collection_id IS NULL"
            sqlite3_exec(db, updateSQL, nil, nil, nil)
            
            Logger.log("Migration completed: collection_id column added", category: Logger.clipboard)
        }
        
        // Seed the default collection if it doesn't exist
        try seedDefaultCollection()
    }
    
    private func seedDefaultCollection() throws {
        let checkSQL = "SELECT COUNT(*) FROM collections WHERE id = 'pinned'"
        var statement: OpaquePointer?
        defer { sqlite3_finalize(statement) }
        
        guard sqlite3_prepare_v2(db, checkSQL, -1, &statement, nil) == SQLITE_OK else { return }
        
        if sqlite3_step(statement) == SQLITE_ROW, sqlite3_column_int(statement, 0) == 0 {
            let insertSQL = "INSERT INTO collections (id, name, sort_order) VALUES ('pinned', 'Pinned', 0)"
            if sqlite3_exec(db, insertSQL, nil, nil, nil) != SQLITE_OK {
                Logger.log("Failed to seed default collection", level: .warning, category: Logger.clipboard)
            } else {
                Logger.log("Seeded default 'Pinned' collection", category: Logger.clipboard)
            }
        }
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
        let precomputedHash = contentHashIfNeeded(for: item)

        // Check if item already exists
        if let existingId = try findExistingItem(item, precomputedHash: precomputedHash) {
            // Update timestamp to move to top
            let updateSQL = "UPDATE clipboard_items SET timestamp = ? WHERE id = ?"
            var statement: OpaquePointer?
            
            defer { sqlite3_finalize(statement) }
            
            if sqlite3_prepare_v2(db, updateSQL, -1, &statement, nil) != SQLITE_OK {
                throw DatabaseError.prepareFailed
            }
            
            sqlite3_bind_double(statement, 1, Date.now.timeIntervalSince1970)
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
        
        try bindClipboardItem(item, to: statement, precomputedHash: precomputedHash)
        sqlite3_bind_double(statement, 8, Date.now.timeIntervalSince1970)
        
        if sqlite3_step(statement) != SQLITE_DONE {
            let errorMessage = String(cString: sqlite3_errmsg(db))
            Logger.log("Error inserting item: \(errorMessage)", level: .error, category: Logger.clipboard)
            throw DatabaseError.insertFailed
        }
        
        let newId = sqlite3_last_insert_rowid(db)
        return .inserted(newId)
    }
    
    private func bindClipboardItem(_ item: ClipboardItem, to statement: OpaquePointer?, precomputedHash: String? = nil) throws {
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
            let hash = precomputedHash ?? calculateHash(for: data)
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
            if let metadata {
                do {
                    let metadataJSON = try JSONEncoder().encode(metadata)
                    let metadataString = String(data: metadataJSON, encoding: .utf8)
                    sqlite3_bind_text(statement, 7, metadataString, -1, SQLITE_TRANSIENT)
                } catch {
                    Logger.log("Failed to encode URL metadata: \(error.localizedDescription)", level: .warning, category: Logger.clipboard)
                    sqlite3_bind_null(statement, 7)
                }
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
            do {
                let metadataJSON = try JSONEncoder().encode(metadata)
                let metadataString = String(data: metadataJSON, encoding: .utf8)
                sqlite3_bind_text(statement, 7, metadataString, -1, SQLITE_TRANSIENT)
            } catch {
                Logger.log("Failed to encode file metadata: \(error.localizedDescription)", level: .warning, category: Logger.clipboard)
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
            let hash = precomputedHash ?? calculateHash(for: data)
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
            if let metadata {
                do {
                    let metadataJSON = try JSONEncoder().encode(metadata)
                    let metadataString = String(data: metadataJSON, encoding: .utf8)
                    sqlite3_bind_text(statement, 7, metadataString, -1, SQLITE_TRANSIENT)
                } catch {
                    Logger.log("Failed to encode code metadata: \(error.localizedDescription)", level: .warning, category: Logger.clipboard)
                    sqlite3_bind_null(statement, 7)
                }
            } else {
                sqlite3_bind_null(statement, 7)
            }
        }
    }

    private func contentHashIfNeeded(for item: ClipboardItem) -> String? {
        switch item {
        case .image(let imageData):
            return calculateHash(for: imageData)
        case .richText(let richTextData):
            return calculateHash(for: richTextData)
        default:
            return nil
        }
    }
    
    private func findExistingItem(_ item: ClipboardItem, precomputedHash: String? = nil) throws -> Int64? {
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
            let hash = precomputedHash ?? calculateHash(for: imageData)
            sql = "SELECT id FROM clipboard_items WHERE item_type = 'image' AND content_hash = ? LIMIT 1"
            compareValue = hash
        case .richText(let richTextData):
            // For rich text, compare by content hash
            let hash = precomputedHash ?? calculateHash(for: richTextData)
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
    
    func fetchUnpinnedItems(limit: Int? = nil, offset: Int = 0) throws -> [ClipboardItem] {
        var sql = """
        SELECT item_type, content_text, content_data, url, file_path, metadata
        FROM clipboard_items
        WHERE is_pinned = 0
        ORDER BY timestamp DESC
        """
        
        if let limit {
            sql += " LIMIT ? OFFSET ?"
            return try executeQuery(sql: sql, limit: limit, offset: offset)
        } else {
            // No limit - fetch all items
            return try executeQuery(sql: sql, limit: nil, offset: nil)
        }
    }
    
    func fetchPinnedItems() throws -> [ClipboardItem] {
        return try fetchPinnedItemsWithLabels().map(\.0)
    }
    
    func fetchPinnedItemsWithLabels(collectionId: String? = nil) throws -> [(ClipboardItem, String?)] {
        let sql: String
        if let collectionId {
            sql = """
            SELECT item_type, content_text, content_data, url, file_path, metadata, pin_label
            FROM clipboard_items
            WHERE is_pinned = 1 AND collection_id = '\(collectionId)'
            ORDER BY pin_order ASC, timestamp DESC
            """
        } else {
            sql = """
            SELECT item_type, content_text, content_data, url, file_path, metadata, pin_label
            FROM clipboard_items
            WHERE is_pinned = 1
            ORDER BY pin_order ASC, timestamp DESC
            """
        }
        
        var statement: OpaquePointer?
        defer { sqlite3_finalize(statement) }
        
        if sqlite3_prepare_v2(db, sql, -1, &statement, nil) != SQLITE_OK {
            throw DatabaseError.queryFailed
        }
        
        var results: [(ClipboardItem, String?)] = []
        
        while sqlite3_step(statement) == SQLITE_ROW {
            if let item = parseClipboardItem(from: statement) {
                var label: String?
                if let labelPointer = sqlite3_column_text(statement, 6) {
                    label = String(cString: labelPointer)
                }
                results.append((item, label))
            }
        }
        
        return results
    }
    
    func fetchAllItems(limit: Int? = nil, offset: Int? = nil) throws -> [ClipboardItem] {
        var sql = """
        SELECT item_type, content_text, content_data, url, file_path, metadata
        FROM clipboard_items
        ORDER BY is_pinned DESC, timestamp DESC
        """
        
        if let limit {
            sql += " LIMIT \(limit)"
            if let offset {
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
        if let limit {
            sqlite3_bind_int(statement, bindIndex, Int32(limit))
            bindIndex += 1
        }
        if let offset {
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
                return .file(fileURL, metadata ?? FileMetadata(fileName: fileURL.lastPathComponent))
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
    
    func togglePin(_ item: ClipboardItem, collectionId: String = "pinned") throws {
        guard let itemId = try findExistingItem(item) else {
            throw DatabaseError.itemNotFound
        }
        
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
        
        let updateSQL: String
        if isPinned {
            updateSQL = "UPDATE clipboard_items SET is_pinned = 0, pin_order = NULL, pin_label = NULL, collection_id = NULL, timestamp = ? WHERE id = ?"
        } else {
            updateSQL = "UPDATE clipboard_items SET is_pinned = 1, pin_order = ?, collection_id = '\(collectionId)' WHERE id = ?"
        }
        
        var updateStatement: OpaquePointer?
        defer { sqlite3_finalize(updateStatement) }
        
        if sqlite3_prepare_v2(db, updateSQL, -1, &updateStatement, nil) != SQLITE_OK {
            throw DatabaseError.updateFailed
        }
        
        let timestamp = Date.now.timeIntervalSince1970
        sqlite3_bind_double(updateStatement, 1, timestamp)
        sqlite3_bind_int64(updateStatement, 2, itemId)
        
        if sqlite3_step(updateStatement) != SQLITE_DONE {
            throw DatabaseError.updateFailed
        }
    }
    
    func updatePinLabel(_ item: ClipboardItem, label: String?) throws {
        guard let itemId = try findExistingItem(item) else {
            throw DatabaseError.itemNotFound
        }
        
        let sql = "UPDATE clipboard_items SET pin_label = ? WHERE id = ?"
        var statement: OpaquePointer?
        defer { sqlite3_finalize(statement) }
        
        if sqlite3_prepare_v2(db, sql, -1, &statement, nil) != SQLITE_OK {
            throw DatabaseError.updateFailed
        }
        
        if let label, !label.isEmpty {
            sqlite3_bind_text(statement, 1, label, -1, SQLITE_TRANSIENT)
        } else {
            sqlite3_bind_null(statement, 1)
        }
        sqlite3_bind_int64(statement, 2, itemId)
        
        if sqlite3_step(statement) != SQLITE_DONE {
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

    func countImageItems() throws -> Int {
        let sql = "SELECT COUNT(*) FROM clipboard_items WHERE item_type = 'image'"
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

    @discardableResult
    func deleteAllImages() throws -> Int {
        let imageCount = try countImageItems()
        guard imageCount > 0 else { return 0 }

        let deleteSQL = "DELETE FROM clipboard_items WHERE item_type = 'image'"
        if sqlite3_exec(db, deleteSQL, nil, nil, nil) != SQLITE_OK {
            throw DatabaseError.deleteFailed
        }

        return imageCount
    }
    
    // MARK: - Database Maintenance
    
    /// Optimize database: reclaim space and rebuild indexes
    func optimize() throws {
        Logger.log("Starting database optimization", category: Logger.clipboard)
        
        // VACUUM reclaims unused space and defragments the database
        // This can significantly reduce file size after many deletes
        if sqlite3_exec(db, "VACUUM;", nil, nil, nil) != SQLITE_OK {
            let errorMessage = String(cString: sqlite3_errmsg(db))
            Logger.log("VACUUM failed: \(errorMessage)", level: .warning, category: Logger.clipboard)
            // Don't throw - vacuum failure is not critical
        }
        
        // ANALYZE updates query optimizer statistics for better performance
        if sqlite3_exec(db, "ANALYZE;", nil, nil, nil) != SQLITE_OK {
            let errorMessage = String(cString: sqlite3_errmsg(db))
            Logger.log("ANALYZE failed: \(errorMessage)", level: .warning, category: Logger.clipboard)
        }
        
        Logger.log("Database optimization complete", category: Logger.clipboard)
    }
    
    /// Get database file size in bytes
    func getDatabaseSize() -> Int64? {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: databasePath),
              let fileSize = attributes[.size] as? Int64 else {
            return nil
        }
        return fileSize
    }
    
    /// Check if database needs optimization (file size vs used space)
    func needsOptimization() -> Bool {
        // Check if freelist (unused pages) is >10% of database
        let sql = "PRAGMA freelist_count;"
        var statement: OpaquePointer?
        defer { sqlite3_finalize(statement) }
        
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else {
            return false
        }
        
        guard sqlite3_step(statement) == SQLITE_ROW else {
            return false
        }
        
        let freelistCount = sqlite3_column_int64(statement, 0)
        
        // Get page count
        let pageCountSQL = "PRAGMA page_count;"
        var pageStatement: OpaquePointer?
        defer { sqlite3_finalize(pageStatement) }
        
        guard sqlite3_prepare_v2(db, pageCountSQL, -1, &pageStatement, nil) == SQLITE_OK else {
            return false
        }
        
        guard sqlite3_step(pageStatement) == SQLITE_ROW else {
            return false
        }
        
        let pageCount = sqlite3_column_int64(pageStatement, 0)
        
        // Optimize if more than 10% free space
        return freelistCount > (pageCount / 10)
    }
    
    // MARK: - Search Operations
    
    func searchItems(query: String, limit: Int = 1000) throws -> [ClipboardItem] {
        let searchPattern = "%\(query)%"
        let sql = """
        SELECT item_type, content_text, content_data, url, file_path, metadata
        FROM clipboard_items
        WHERE content_text LIKE ? COLLATE NOCASE 
           OR url LIKE ? COLLATE NOCASE 
           OR file_path LIKE ? COLLATE NOCASE
           OR pin_label LIKE ? COLLATE NOCASE
        ORDER BY is_pinned DESC, timestamp DESC
        LIMIT ?
        """
        
        var statement: OpaquePointer?
        defer { sqlite3_finalize(statement) }
        
        if sqlite3_prepare_v2(db, sql, -1, &statement, nil) != SQLITE_OK {
            throw DatabaseError.queryFailed
        }
        
        sqlite3_bind_text(statement, 1, searchPattern, -1, SQLITE_TRANSIENT)
        sqlite3_bind_text(statement, 2, searchPattern, -1, SQLITE_TRANSIENT)
        sqlite3_bind_text(statement, 3, searchPattern, -1, SQLITE_TRANSIENT)
        sqlite3_bind_text(statement, 4, searchPattern, -1, SQLITE_TRANSIENT)
        sqlite3_bind_int(statement, 5, Int32(limit))
        
        var items: [ClipboardItem] = []
        
        while sqlite3_step(statement) == SQLITE_ROW {
            if let item = parseClipboardItem(from: statement) {
                items.append(item)
            }
        }
        
        return items
    }
    
    func countSearchResults(query: String) throws -> Int {
        let searchPattern = "%\(query)%"
        let sql = """
        SELECT COUNT(*) FROM clipboard_items
        WHERE content_text LIKE ? COLLATE NOCASE 
           OR url LIKE ? COLLATE NOCASE 
           OR file_path LIKE ? COLLATE NOCASE
           OR pin_label LIKE ? COLLATE NOCASE
        """
        
        var statement: OpaquePointer?
        defer { sqlite3_finalize(statement) }
        
        if sqlite3_prepare_v2(db, sql, -1, &statement, nil) != SQLITE_OK {
            throw DatabaseError.queryFailed
        }
        
        sqlite3_bind_text(statement, 1, searchPattern, -1, SQLITE_TRANSIENT)
        sqlite3_bind_text(statement, 2, searchPattern, -1, SQLITE_TRANSIENT)
        sqlite3_bind_text(statement, 3, searchPattern, -1, SQLITE_TRANSIENT)
        sqlite3_bind_text(statement, 4, searchPattern, -1, SQLITE_TRANSIENT)
        
        if sqlite3_step(statement) == SQLITE_ROW {
            return Int(sqlite3_column_int(statement, 0))
        }
        
        return 0
    }
    
    // MARK: - Collection Operations
    
    func fetchCollections() throws -> [(id: String, name: String)] {
        let sql = "SELECT id, name FROM collections ORDER BY sort_order ASC"
        var statement: OpaquePointer?
        defer { sqlite3_finalize(statement) }
        
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else {
            throw DatabaseError.queryFailed
        }
        
        var results: [(id: String, name: String)] = []
        while sqlite3_step(statement) == SQLITE_ROW {
            guard let idPointer = sqlite3_column_text(statement, 0),
                  let namePointer = sqlite3_column_text(statement, 1) else { continue }
            results.append((id: String(cString: idPointer), name: String(cString: namePointer)))
        }
        return results
    }
    
    static let maxCollections = 3
    
    func createCollection(name: String) throws -> String {
        let existing = try fetchCollections()
        guard existing.count < Self.maxCollections else {
            throw DatabaseError.updateFailed
        }
        
        let id = UUID().uuidString.lowercased()
        let sortOrder = existing.count
        
        let sql = "INSERT INTO collections (id, name, sort_order) VALUES (?, ?, ?)"
        var statement: OpaquePointer?
        defer { sqlite3_finalize(statement) }
        
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else {
            throw DatabaseError.prepareFailed
        }
        
        sqlite3_bind_text(statement, 1, id, -1, SQLITE_TRANSIENT)
        sqlite3_bind_text(statement, 2, name, -1, SQLITE_TRANSIENT)
        sqlite3_bind_int(statement, 3, Int32(sortOrder))
        
        guard sqlite3_step(statement) == SQLITE_DONE else {
            throw DatabaseError.insertFailed
        }
        
        Logger.log("Created collection '\(name)' with id \(id)", category: Logger.clipboard)
        return id
    }
    
    func renameCollection(id: String, name: String) throws {
        guard id != "pinned" else { return }
        
        let sql = "UPDATE collections SET name = ? WHERE id = ?"
        var statement: OpaquePointer?
        defer { sqlite3_finalize(statement) }
        
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else {
            throw DatabaseError.prepareFailed
        }
        
        sqlite3_bind_text(statement, 1, name, -1, SQLITE_TRANSIENT)
        sqlite3_bind_text(statement, 2, id, -1, SQLITE_TRANSIENT)
        
        guard sqlite3_step(statement) == SQLITE_DONE else {
            throw DatabaseError.updateFailed
        }
    }
    
    func deleteCollection(id: String) throws {
        guard id != "pinned" else { return }
        
        // Unpin all items in this collection
        let unpinSQL = "UPDATE clipboard_items SET is_pinned = 0, pin_order = NULL, pin_label = NULL, collection_id = NULL, timestamp = ? WHERE collection_id = ?"
        var unpinStatement: OpaquePointer?
        defer { sqlite3_finalize(unpinStatement) }
        
        guard sqlite3_prepare_v2(db, unpinSQL, -1, &unpinStatement, nil) == SQLITE_OK else {
            throw DatabaseError.prepareFailed
        }
        
        sqlite3_bind_double(unpinStatement, 1, Date.now.timeIntervalSince1970)
        sqlite3_bind_text(unpinStatement, 2, id, -1, SQLITE_TRANSIENT)
        sqlite3_step(unpinStatement)
        
        // Delete the collection
        let deleteSQL = "DELETE FROM collections WHERE id = ?"
        var deleteStatement: OpaquePointer?
        defer { sqlite3_finalize(deleteStatement) }
        
        guard sqlite3_prepare_v2(db, deleteSQL, -1, &deleteStatement, nil) == SQLITE_OK else {
            throw DatabaseError.prepareFailed
        }
        
        sqlite3_bind_text(deleteStatement, 1, id, -1, SQLITE_TRANSIENT)
        sqlite3_step(deleteStatement)
        
        Logger.log("Deleted collection \(id)", category: Logger.clipboard)
    }
    
    func getCollectionId(for item: ClipboardItem) throws -> String? {
        guard let itemId = try findExistingItem(item) else { return nil }
        
        let sql = "SELECT collection_id FROM clipboard_items WHERE id = ?"
        var statement: OpaquePointer?
        defer { sqlite3_finalize(statement) }
        
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else { return nil }
        sqlite3_bind_int64(statement, 1, itemId)
        
        if sqlite3_step(statement) == SQLITE_ROW, let pointer = sqlite3_column_text(statement, 0) {
            return String(cString: pointer)
        }
        return nil
    }
    
    func moveItemToCollection(_ item: ClipboardItem, collectionId: String) throws {
        guard let itemId = try findExistingItem(item) else {
            throw DatabaseError.itemNotFound
        }
        
        let sql = "UPDATE clipboard_items SET collection_id = ?, is_pinned = 1 WHERE id = ?"
        var statement: OpaquePointer?
        defer { sqlite3_finalize(statement) }
        
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else {
            throw DatabaseError.prepareFailed
        }
        
        sqlite3_bind_text(statement, 1, collectionId, -1, SQLITE_TRANSIENT)
        sqlite3_bind_int64(statement, 2, itemId)
        
        guard sqlite3_step(statement) == SQLITE_DONE else {
            throw DatabaseError.updateFailed
        }
    }
}
