import Foundation

enum ClipboardChangeType {
    case itemAdded(ClipboardItem, at: Int)
    case itemRemoved(at: Int)
    case itemMovedToTop(ClipboardItem, from: Int)
    case itemPinned(ClipboardItem)
    case itemUnpinned(ClipboardItem)
    case fullRebuild
}
