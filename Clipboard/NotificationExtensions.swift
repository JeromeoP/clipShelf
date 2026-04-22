//
//  NotificationExtensions.swift
//  Clipboard
//
//  Created by Jerome Planken on 24/12/2024.
//

import Foundation

extension Notification.Name {
    static let shortcutUpdated = Notification.Name("shortcutUpdated")
    static let clipboardHistoryDidChange = Notification.Name("clipboardHistoryDidChange")
    static let shouldShowShortcutTip = Notification.Name("shouldShowShortcutTip")
    static let toggleClipboardHistory = Notification.Name("toggleClipboardHistory")
    static let onboardingDidNavigateClipboard = Notification.Name("onboardingDidNavigateClipboard")
    static let onboardingDidCopyWithKeyboard = Notification.Name("onboardingDidCopyWithKeyboard")
    static let onboardingCompleted = Notification.Name("onboardingCompleted")
    static let clipboardItemCopiedFromClipShelf = Notification.Name("clipboardItemCopiedFromClipShelf")
    static let purchaseCompleted = Notification.Name("PurchaseCompleted")
}
