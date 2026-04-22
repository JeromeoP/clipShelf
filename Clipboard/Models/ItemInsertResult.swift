import Foundation

enum ItemInsertResult: Sendable {
    case inserted(Int64)
    case movedToTop(Int64)
}
