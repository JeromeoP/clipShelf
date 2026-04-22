import Foundation

struct CodeMetadata: Codable, Hashable, Sendable {
    var language: String?
    
    init(language: String? = nil) {
        self.language = language
    }
}
