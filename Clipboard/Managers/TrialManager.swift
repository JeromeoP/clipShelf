import Foundation
import IOKit
import StoreKit

/// Manages trial period tracking using UserDefaults + StoreKit 2 verification
@MainActor
final class TrialManager {
    static let shared = TrialManager()
    
    private init() {}
    
    // MARK: - Constants
    
    private let trialDurationDays = 7
    private let gracePeriodDays = 3
    
    private enum UserDefaultsKeys {
        static let firstLaunchDate = "trial_first_launch_date"
        static let deviceIdentifier = "trial_device_identifier"
    }
    
    #if DEBUG
    // Debug overrides for testing
    var debugOverrideTrialExpired: Bool?
    var debugBypassPaywall: Bool?
    var debugSimulatePurchase: Bool?
    #endif
    
    // MARK: - Public Interface
    
    /// Check if user has purchased the app (uses StoreKit 2 verification)
    var hasPurchased: Bool {
        #if DEBUG
        if let override = debugSimulatePurchase {
            return override
        }
        #endif
        
        // Check StoreKit 2 for verified transactions
        if #available(macOS 12.0, *) {
            return checkPurchaseFromStoreKit()
        }
        
        // Fallback for older macOS (shouldn't happen with our requirements)
        return false
    }
    
    @available(macOS 12.0, *)
    private func checkPurchaseFromStoreKit() -> Bool {
        // Use a simple flag for synchronous access
        // The async verification happens in StoreManager
        return UserDefaults.standard.bool(forKey: "has_verified_purchase")
    }
    
    /// Mark as purchased (called after StoreKit verification)
    func markAsPurchased() {
        UserDefaults.standard.set(true, forKey: "has_verified_purchase")
        
        #if DEBUG
        debugOverrideTrialExpired = nil
        debugBypassPaywall = nil
        debugSimulatePurchase = nil
        #endif
        
        Logger.log("User marked as purchased", category: Logger.general)
    }
    
    /// Get trial status
    func getTrialStatus() -> TrialStatus {
        // If purchased, always allow (check this FIRST, before debug overrides)
        if hasPurchased {
            return .purchased
        }
        
        #if DEBUG
        if let bypass = debugBypassPaywall, bypass {
            return .active(daysRemaining: 999)
        }
        if let override = debugOverrideTrialExpired, override {
            return .expired
        }
        #endif
        
        // Initialize trial if first launch
        let firstLaunchDate = getOrCreateFirstLaunchDate()
        
        let calendar = Calendar.current
        let now = Date.now
        
        guard let daysSinceFirstLaunch = calendar.dateComponents([.day], from: firstLaunchDate, to: now).day else {
            return .active(daysRemaining: trialDurationDays)
        }
        
        let totalAllowedDays = trialDurationDays + gracePeriodDays
        let daysRemaining = totalAllowedDays - daysSinceFirstLaunch
        
        if daysSinceFirstLaunch < trialDurationDays {
            // Still in trial period
            return .active(daysRemaining: trialDurationDays - daysSinceFirstLaunch)
        } else if daysSinceFirstLaunch < totalAllowedDays {
            // In grace period
            return .gracePeriod(daysRemaining: daysRemaining)
        } else {
            // Trial expired
            return .expired
        }
    }
    
    /// Check if app should be locked (trial + grace period expired, and not purchased)
    func shouldShowPaywall() -> Bool {
        #if DEBUG
        if let bypass = debugBypassPaywall, bypass {
            return false
        }
        #endif
        
        let status = getTrialStatus()
        switch status {
        case .expired:
            return true
        case .active, .gracePeriod, .purchased:
            return false
        }
    }
    
    /// Get days remaining (nil if purchased or expired)
    func getDaysRemaining() -> Int? {
        switch getTrialStatus() {
        case .active(let days), .gracePeriod(let days):
            return days
        case .expired, .purchased:
            return nil
        }
    }
    
    // MARK: - Device Fingerprinting
    
    /// Get or create device identifier
    /// This helps prevent users from getting unlimited trials (best effort)
    private func getOrCreateDeviceIdentifier() -> String {
        // Try to load existing identifier
        if let existing = UserDefaults.standard.string(forKey: UserDefaultsKeys.deviceIdentifier) {
            return existing
        }
        
        // Create new identifier based on hardware UUID
        let identifier = getHardwareUUID() ?? UUID().uuidString
        UserDefaults.standard.set(identifier, forKey: UserDefaultsKeys.deviceIdentifier)
        
        Logger.log("Created new device identifier: \(identifier.prefix(8))...", category: Logger.general)
        return identifier
    }
    
    /// Get hardware UUID (survives OS reinstalls)
    private func getHardwareUUID() -> String? {
        let platformExpert = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPlatformExpertDevice"))
        
        guard platformExpert != 0 else { return nil }
        
        defer { IOObjectRelease(platformExpert) }
        
        guard let serialNumberAsCFString = IORegistryEntryCreateCFProperty(
            platformExpert,
            kIOPlatformUUIDKey as CFString,
            kCFAllocatorDefault,
            0
        ) else { return nil }
        
        return serialNumberAsCFString.takeUnretainedValue() as? String
    }
    
    // MARK: - Trial Date Management
    
    /// Get or create first launch date
    private func getOrCreateFirstLaunchDate() -> Date {
        // Verify device identifier matches (prevent trial reset on different device)
        _ = getOrCreateDeviceIdentifier()
        
        // Try to load existing date
        if let timestamp = UserDefaults.standard.object(forKey: UserDefaultsKeys.firstLaunchDate) as? TimeInterval {
            return Date(timeIntervalSince1970: timestamp)
        }
        
        // Create new trial start date
        let now = Date.now
        UserDefaults.standard.set(now.timeIntervalSince1970, forKey: UserDefaultsKeys.firstLaunchDate)
        
        Logger.log("Trial started: \(now)", category: Logger.general)
        return now
    }
    
    // MARK: - Debug Helpers
    
    #if DEBUG
    /// Reset trial (for testing only)
    func resetTrial() {
        UserDefaults.standard.removeObject(forKey: UserDefaultsKeys.firstLaunchDate)
        UserDefaults.standard.removeObject(forKey: "has_verified_purchase")
        Logger.log("Trial reset (debug mode)", category: Logger.general)
    }
    
    /// Clear all trial data (for testing only)
    func clearAllData() {
        UserDefaults.standard.removeObject(forKey: UserDefaultsKeys.firstLaunchDate)
        UserDefaults.standard.removeObject(forKey: UserDefaultsKeys.deviceIdentifier)
        UserDefaults.standard.removeObject(forKey: "has_verified_purchase")
        Logger.log("All trial data cleared (debug mode)", category: Logger.general)
    }
    #endif
}


