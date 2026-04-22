import Foundation

struct PinnedCollection: Identifiable, Equatable, Sendable {
    let id: String
    var name: String
    
    static let defaultCollection = PinnedCollection(id: "pinned", name: "Pinned")
}
