//
//  NotificationExtensions.swift
//  Clipboard
//
//  Created by Jerome Planken on 24/12/2024.
//

import Foundation

extension Notification.Name {
    static let shortcutUpdated = Notification.Name("shortcutUpdated")
    static let clipboardHistoryUpdated = Notification.Name("clipboardHistoryUpdated")
    static let toggleClipboardHistory = Notification.Name("toggleClipboardHistory")
}
