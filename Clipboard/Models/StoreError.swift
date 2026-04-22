import Foundation

enum StoreError: LocalizedError, Equatable {
    case productNotFound
    case paymentsDisabled
    case purchaseCancelled
    case purchasePending
    case unknownError
    
    var errorDescription: String? {
        switch self {
        case .productNotFound: "Product not found in App Store"
        case .paymentsDisabled: "Purchases are disabled on this device"
        case .purchaseCancelled: "Purchase was cancelled"
        case .purchasePending: "Purchase is pending approval"
        case .unknownError: "An unknown error occurred"
        }
    }
}
