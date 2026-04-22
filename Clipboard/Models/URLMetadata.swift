import Foundation

struct URLMetadata: Codable, Hashable, Sendable {
    var title: String?
    var domain: String?
    
    init(title: String? = nil, domain: String? = nil) {
        self.title = title
        self.domain = domain
    }
}
