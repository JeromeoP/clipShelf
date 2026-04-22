import Foundation

enum TrialStatus {
    case active(daysRemaining: Int)
    case gracePeriod(daysRemaining: Int)
    case expired
    case purchased
    
    var description: String {
        switch self {
        case .active(let days):
            "Trial: \(days) day\(days == 1 ? "" : "s") remaining"
        case .gracePeriod(let days):
            "Grace Period: \(days) day\(days == 1 ? "" : "s") remaining"
        case .expired:
            "Trial Expired"
        case .purchased:
            "Lifetime License"
        }
    }
    
    var isActive: Bool {
        switch self {
        case .active, .gracePeriod, .purchased:
            true
        case .expired:
            false
        }
    }
}
