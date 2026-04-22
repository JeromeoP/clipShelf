import Foundation
import StoreKit

@available(macOS 12.0, *)
final class StoreManager: NSObject, @unchecked Sendable {
    static let shared = StoreManager()
    
    static let lifetimePurchaseProductID = "Jerome.Clipboard.lifetime"
    
    private var products: [Product] = []
    private var transactionTask: Task<Void, Never>?
    
    private override init() {
        super.init()
        transactionTask = listenForTransactions()
        
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(100))
            await checkForExistingPurchases()
        }
    }
    
    deinit {
        transactionTask?.cancel()
    }
    
    // MARK: - Transaction Listener
    
    private func listenForTransactions() -> Task<Void, Never> {
        Task {
            for await result in Transaction.updates {
                await handle(transactionResult: result)
            }
        }
    }
    
    private func handle(transactionResult: VerificationResult<Transaction>) async {
        guard case .verified(let transaction) = transactionResult else {
            Logger.log("Transaction verification failed", category: Logger.general)
            return
        }
        
        Logger.log("Transaction verified: \(transaction.productID)", category: Logger.general)
        await transaction.finish()
        
        if transaction.productID == Self.lifetimePurchaseProductID {
            await MainActor.run {
                TrialManager.shared.markAsPurchased()
                NotificationCenter.default.post(name: .purchaseCompleted, object: nil)
            }
        }
    }
    
    // MARK: - Product Fetching
    
    @MainActor
    func fetchProducts() async throws -> [Product] {
        let fetchedProducts = try await Product.products(for: [Self.lifetimePurchaseProductID])
        self.products = fetchedProducts
        Logger.log("Received \(fetchedProducts.count) product(s) from App Store", category: Logger.general)
        
        for product in fetchedProducts {
            Logger.log("Product: \(product.id) - \(product.displayPrice)", category: Logger.general)
        }
        
        guard !fetchedProducts.isEmpty else {
            throw StoreError.productNotFound
        }
        return fetchedProducts
    }
    
    func getLifetimeProduct() -> Product? {
        products.first { $0.id == Self.lifetimePurchaseProductID }
    }
    
    // MARK: - Purchase
    
    @MainActor
    func purchaseLifetime() async throws -> Transaction {
        let product: Product
        if let existing = getLifetimeProduct() {
            product = existing
        } else {
            let fetched = try await fetchProducts()
            guard let first = fetched.first else {
                throw StoreError.productNotFound
            }
            product = first
        }
        
        Logger.log("Initiated purchase for: \(product.id)", category: Logger.general)
        let result = try await product.purchase()
        return try handlePurchaseResult(result)
    }
    
    @MainActor
    private func handlePurchaseResult(_ result: Product.PurchaseResult) throws -> Transaction {
        switch result {
        case .success(let verification):
            switch verification {
            case .verified(let transaction):
                Logger.log("Transaction verified: \(transaction.productID), ID: \(transaction.id)", category: Logger.general)
                TrialManager.shared.markAsPurchased()
                Task { await transaction.finish() }
                NotificationCenter.default.post(name: .purchaseCompleted, object: nil)
                return transaction
                
            case .unverified(let transaction, let error):
                Logger.logError(error, message: "Transaction not verified", category: Logger.general)
                Task { await transaction.finish() }
                throw error
            }
            
        case .userCancelled:
            Logger.log("Purchase cancelled by user", category: Logger.general)
            throw StoreError.purchaseCancelled
            
        case .pending:
            Logger.log("Purchase pending (awaiting approval)", category: Logger.general)
            throw StoreError.purchasePending
            
        @unknown default:
            Logger.log("Unknown purchase result", category: Logger.general)
            throw StoreError.unknownError
        }
    }
    
    // MARK: - Restore Purchases
    
    @MainActor
    func restorePurchases() async throws -> Bool {
        Logger.log("Restoring purchases", category: Logger.general)
        try await AppStore.sync()
        let hasPurchase = await checkForExistingPurchase()
        
        if hasPurchase {
            Logger.log("Restore completed successfully", category: Logger.general)
            TrialManager.shared.markAsPurchased()
            NotificationCenter.default.post(name: .purchaseCompleted, object: nil)
        } else {
            Logger.log("No purchases found to restore", category: Logger.general)
        }
        return hasPurchase
    }
    
    private func checkForExistingPurchase() async -> Bool {
        for await result in Transaction.currentEntitlements {
            guard case .verified(let transaction) = result else { continue }
            if transaction.productID == Self.lifetimePurchaseProductID {
                Logger.log("Found purchase to restore: \(transaction.productID)", category: Logger.general)
                return true
            }
        }
        return false
    }
    
    private func checkForExistingPurchases() async {
        #if DEBUG
        if !UserDefaults.standard.bool(forKey: "has_verified_purchase") {
            Logger.log("Debug mode: No local purchase flag, skipping StoreKit restore", category: Logger.general)
            return
        }
        #endif
        
        Logger.log("Checking for existing purchases on launch", category: Logger.general)
        
        for await result in Transaction.currentEntitlements {
            guard case .verified(let transaction) = result else {
                Logger.log("Unverified transaction found, skipping", category: Logger.general)
                continue
            }
            
            if transaction.productID == Self.lifetimePurchaseProductID {
                Logger.log("Found verified purchase on launch: \(transaction.productID)", category: Logger.general)
                await MainActor.run {
                    TrialManager.shared.markAsPurchased()
                }
                break
            }
        }
        
        Logger.log("Purchase check complete", category: Logger.general)
    }
    
    // MARK: - Price Formatting
    
    func getFormattedPrice() -> String? {
        guard let product = getLifetimeProduct() else { return nil }
        return product.displayPrice
    }
}
