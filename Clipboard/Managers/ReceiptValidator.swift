import Foundation
import StoreKit

/// Modern receipt validation using StoreKit 2
@available(macOS 12.0, *)
final class ReceiptValidator {
    static let shared = ReceiptValidator()
    
    private init() {}
    
    // MARK: - Receipt Validation
    
    /// Validate using StoreKit 2 - checks for lifetime purchase
    func validateReceipt(productIdentifier: String) async -> Bool {
        do {
            // Get app transaction
            let appTransaction = try await AppTransaction.shared
            
            // Verify it's not revoked or refunded
            guard case .verified(let transaction) = appTransaction else {
                Logger.log("App transaction not verified", category: Logger.general)
                return false
            }
            
            Logger.log("App transaction verified for bundle ID: \(transaction.bundleID)", category: Logger.general)
            
            // Check for specific product purchase
            return await hasActivePurchase(productIdentifier: productIdentifier)
            
        } catch {
            Logger.logError(error, message: "Failed to get app transaction", category: Logger.general)
            return false
        }
    }
    
    /// Check if user has an active purchase for the product
    private func hasActivePurchase(productIdentifier: String) async -> Bool {
        // Get all transactions
        var foundPurchase = false
        
        for await result in Transaction.currentEntitlements {
            guard case .verified(let transaction) = result else {
                continue
            }
            
            // Check if this is our product and not revoked
            if transaction.productID == productIdentifier && transaction.revocationDate == nil {
                Logger.log("Found verified purchase for: \(productIdentifier)", category: Logger.general)
                foundPurchase = true
                break
            }
        }
        
        return foundPurchase
    }
    
    /// Legacy synchronous wrapper for backward compatibility
    func validateReceipt(productIdentifier: String) -> Bool {
        // For synchronous calls, just return false
        // The async version should be used instead
        Logger.log("Synchronous receipt validation called - use async version", category: Logger.general)
        return false
    }
}

