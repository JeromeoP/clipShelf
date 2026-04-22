import AppKit
import Carbon

/// Keyboard key codes and constants to replace magic numbers
enum KeyboardKey {
    static let f: UInt16 = 3
    static let space: UInt16 = 49
    static let delete: UInt16 = 51
    static let escape: UInt16 = 53
    static let p: UInt16 = 35
    static let u: UInt16 = 32
    static let l: UInt16 = 37
    static let o: UInt16 = 31
    static let e: UInt16 = 14
    static let downArrow: UInt16 = 125
    static let upArrow: UInt16 = 126
    static let leftArrow: UInt16 = 123
    static let rightArrow: UInt16 = 124
}

/// Keyboard modifier flags for readability
extension NSEvent.ModifierFlags {
    static let command = NSEvent.ModifierFlags.command
}

struct KeyboardShortcut {
    static let defaultShortcut = "⌘ ⇧ V"
    static let presetShortcuts = ["⌘ ⇧ V", "⌘ ⌥ V", "⌃ ⌥ V"]

    static func formatShortcut(from event: NSEvent) -> String? {
        let modifierFlags = event.modifierFlags.intersection([.command, .control, .option, .shift])
        guard modifierFlags.isDisjoint(with: [.command, .control, .option, .shift]) == false else {
            return nil
        }

        guard let key = keyDisplay(for: UInt32(event.keyCode)) else {
            return nil
        }

        return modifierSymbols(for: modifierFlags) + " " + key
    }

    static func parseHotKey(from shortcut: String) -> (keyCode: UInt32, modifiers: UInt32)? {
        let trimmedShortcut = shortcut.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedShortcut.isEmpty else {
            return nil
        }

        var modifiers: UInt32 = 0
        let lowercased = trimmedShortcut.lowercased()

        if lowercased.contains("⌘") || lowercased.contains("cmd") || lowercased.contains("command") {
            modifiers |= UInt32(cmdKey)
        }
        if lowercased.contains("⌃") || lowercased.contains("ctrl") || lowercased.contains("control") {
            modifiers |= UInt32(controlKey)
        }
        if lowercased.contains("⌥") || lowercased.contains("alt") || lowercased.contains("option") {
            modifiers |= UInt32(optionKey)
        }
        if lowercased.contains("⇧") || lowercased.contains("shift") {
            modifiers |= UInt32(shiftKey)
        }

        // Global shortcuts should always include at least one modifier.
        guard modifiers != 0 else {
            return nil
        }

        let normalized = lowercased
            .replacing("+", with: " ")
            .replacing("⌘", with: " ")
            .replacing("⌃", with: " ")
            .replacing("⌥", with: " ")
            .replacing("⇧", with: " ")

        let tokens = normalized
            .split(whereSeparator: { $0.isWhitespace })
            .map(String.init)

        guard let keyToken = tokens.last(where: { !isModifierToken($0) }) else {
            return nil
        }

        guard let keyCode = keyCode(for: keyToken) else {
            return nil
        }

        return (keyCode, modifiers)
    }

    private static func modifierSymbols(for flags: NSEvent.ModifierFlags) -> String {
        var symbols: [String] = []
        if flags.contains(.command) { symbols.append("⌘") }
        if flags.contains(.control) { symbols.append("⌃") }
        if flags.contains(.option) { symbols.append("⌥") }
        if flags.contains(.shift) { symbols.append("⇧") }
        return symbols.joined(separator: " ")
    }

    private static func isModifierToken(_ token: String) -> Bool {
        switch token {
        case "cmd", "command", "ctrl", "control", "alt", "option", "shift":
            return true
        default:
            return false
        }
    }

    private static func keyDisplay(for keyCode: UInt32) -> String? {
        if let letter = keyCodeToDisplayKey[keyCode] {
            return letter
        }
        return nil
    }

    private static func keyCode(for token: String) -> UInt32? {
        let upperToken = token.uppercased()
        if let code = displayKeyToKeyCode[upperToken] {
            return code
        }

        switch upperToken {
        case "ESC":
            return UInt32(kVK_Escape)
        case "RETURN":
            return UInt32(kVK_Return)
        case "ENTER":
            return UInt32(kVK_Return)
        case "SPACE":
            return UInt32(kVK_Space)
        case "UP":
            return UInt32(kVK_UpArrow)
        case "DOWN":
            return UInt32(kVK_DownArrow)
        case "LEFT":
            return UInt32(kVK_LeftArrow)
        case "RIGHT":
            return UInt32(kVK_RightArrow)
        default:
            return nil
        }
    }

    private static let displayKeyToKeyCode: [String: UInt32] = [
        "A": UInt32(kVK_ANSI_A),
        "B": UInt32(kVK_ANSI_B),
        "C": UInt32(kVK_ANSI_C),
        "D": UInt32(kVK_ANSI_D),
        "E": UInt32(kVK_ANSI_E),
        "F": UInt32(kVK_ANSI_F),
        "G": UInt32(kVK_ANSI_G),
        "H": UInt32(kVK_ANSI_H),
        "I": UInt32(kVK_ANSI_I),
        "J": UInt32(kVK_ANSI_J),
        "K": UInt32(kVK_ANSI_K),
        "L": UInt32(kVK_ANSI_L),
        "M": UInt32(kVK_ANSI_M),
        "N": UInt32(kVK_ANSI_N),
        "O": UInt32(kVK_ANSI_O),
        "P": UInt32(kVK_ANSI_P),
        "Q": UInt32(kVK_ANSI_Q),
        "R": UInt32(kVK_ANSI_R),
        "S": UInt32(kVK_ANSI_S),
        "T": UInt32(kVK_ANSI_T),
        "U": UInt32(kVK_ANSI_U),
        "V": UInt32(kVK_ANSI_V),
        "W": UInt32(kVK_ANSI_W),
        "X": UInt32(kVK_ANSI_X),
        "Y": UInt32(kVK_ANSI_Y),
        "Z": UInt32(kVK_ANSI_Z),
        "0": UInt32(kVK_ANSI_0),
        "1": UInt32(kVK_ANSI_1),
        "2": UInt32(kVK_ANSI_2),
        "3": UInt32(kVK_ANSI_3),
        "4": UInt32(kVK_ANSI_4),
        "5": UInt32(kVK_ANSI_5),
        "6": UInt32(kVK_ANSI_6),
        "7": UInt32(kVK_ANSI_7),
        "8": UInt32(kVK_ANSI_8),
        "9": UInt32(kVK_ANSI_9),
        "SPACE": UInt32(kVK_Space),
        "RETURN": UInt32(kVK_Return),
        "TAB": UInt32(kVK_Tab),
        "ESCAPE": UInt32(kVK_Escape),
        "DELETE": UInt32(kVK_Delete),
        "UP": UInt32(kVK_UpArrow),
        "DOWN": UInt32(kVK_DownArrow),
        "LEFT": UInt32(kVK_LeftArrow),
        "RIGHT": UInt32(kVK_RightArrow),
        "F1": UInt32(kVK_F1),
        "F2": UInt32(kVK_F2),
        "F3": UInt32(kVK_F3),
        "F4": UInt32(kVK_F4),
        "F5": UInt32(kVK_F5),
        "F6": UInt32(kVK_F6),
        "F7": UInt32(kVK_F7),
        "F8": UInt32(kVK_F8),
        "F9": UInt32(kVK_F9),
        "F10": UInt32(kVK_F10),
        "F11": UInt32(kVK_F11),
        "F12": UInt32(kVK_F12)
    ]

    private static let keyCodeToDisplayKey: [UInt32: String] = [
        UInt32(kVK_ANSI_A): "A",
        UInt32(kVK_ANSI_B): "B",
        UInt32(kVK_ANSI_C): "C",
        UInt32(kVK_ANSI_D): "D",
        UInt32(kVK_ANSI_E): "E",
        UInt32(kVK_ANSI_F): "F",
        UInt32(kVK_ANSI_G): "G",
        UInt32(kVK_ANSI_H): "H",
        UInt32(kVK_ANSI_I): "I",
        UInt32(kVK_ANSI_J): "J",
        UInt32(kVK_ANSI_K): "K",
        UInt32(kVK_ANSI_L): "L",
        UInt32(kVK_ANSI_M): "M",
        UInt32(kVK_ANSI_N): "N",
        UInt32(kVK_ANSI_O): "O",
        UInt32(kVK_ANSI_P): "P",
        UInt32(kVK_ANSI_Q): "Q",
        UInt32(kVK_ANSI_R): "R",
        UInt32(kVK_ANSI_S): "S",
        UInt32(kVK_ANSI_T): "T",
        UInt32(kVK_ANSI_U): "U",
        UInt32(kVK_ANSI_V): "V",
        UInt32(kVK_ANSI_W): "W",
        UInt32(kVK_ANSI_X): "X",
        UInt32(kVK_ANSI_Y): "Y",
        UInt32(kVK_ANSI_Z): "Z",
        UInt32(kVK_ANSI_0): "0",
        UInt32(kVK_ANSI_1): "1",
        UInt32(kVK_ANSI_2): "2",
        UInt32(kVK_ANSI_3): "3",
        UInt32(kVK_ANSI_4): "4",
        UInt32(kVK_ANSI_5): "5",
        UInt32(kVK_ANSI_6): "6",
        UInt32(kVK_ANSI_7): "7",
        UInt32(kVK_ANSI_8): "8",
        UInt32(kVK_ANSI_9): "9",
        UInt32(kVK_Space): "SPACE",
        UInt32(kVK_Return): "RETURN",
        UInt32(kVK_Tab): "TAB",
        UInt32(kVK_Escape): "ESCAPE",
        UInt32(kVK_Delete): "DELETE",
        UInt32(kVK_UpArrow): "UP",
        UInt32(kVK_DownArrow): "DOWN",
        UInt32(kVK_LeftArrow): "LEFT",
        UInt32(kVK_RightArrow): "RIGHT",
        UInt32(kVK_F1): "F1",
        UInt32(kVK_F2): "F2",
        UInt32(kVK_F3): "F3",
        UInt32(kVK_F4): "F4",
        UInt32(kVK_F5): "F5",
        UInt32(kVK_F6): "F6",
        UInt32(kVK_F7): "F7",
        UInt32(kVK_F8): "F8",
        UInt32(kVK_F9): "F9",
        UInt32(kVK_F10): "F10",
        UInt32(kVK_F11): "F11",
        UInt32(kVK_F12): "F12"
    ]
}
