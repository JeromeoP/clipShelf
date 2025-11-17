import AppKit

/// Keyboard key codes and constants to replace magic numbers
enum KeyboardKey {
    static let f: UInt16 = 3
    static let space: UInt16 = 49
    static let delete: UInt16 = 51
    static let escape: UInt16 = 53
    static let p: UInt16 = 35
    static let u: UInt16 = 32
    static let o: UInt16 = 31
    static let downArrow: UInt16 = 125
    static let upArrow: UInt16 = 126
}

/// Keyboard modifier flags for readability
extension NSEvent.ModifierFlags {
    static let command = NSEvent.ModifierFlags.command
}

