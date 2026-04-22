import Foundation

struct FileMetadata: Codable, Hashable, Sendable {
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
