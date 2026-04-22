import Foundation

enum DatabaseError: LocalizedError {
    case cannotOpenDatabase
    case cannotCreateTable
    case prepareFailed
    case insertFailed
    case updateFailed
    case deleteFailed
    case queryFailed
    case itemNotFound
    
    var errorDescription: String? {
        switch self {
        case .cannotOpenDatabase: "Unable to open the clipboard database"
        case .cannotCreateTable: "Unable to initialize the database schema"
        case .prepareFailed: "Failed to prepare a database statement"
        case .insertFailed: "Failed to save the clipboard item"
        case .updateFailed: "Failed to update the clipboard item"
        case .deleteFailed: "Failed to delete the clipboard item"
        case .queryFailed: "Failed to read from the clipboard database"
        case .itemNotFound: "The clipboard item was not found"
        }
    }
}
