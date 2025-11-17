import os.log
import Foundation

/// A logging utility that provides structured logging using Apple's unified logging system.
enum Logger {
    /// Main subsystem identifier for the app
    private static let subsystem = Bundle.main.bundleIdentifier ?? "com.clipboard"
    
    /// Different logging categories for better organization
    static let clipboard = OSLog(subsystem: subsystem, category: "clipboard")
    static let preferences = OSLog(subsystem: subsystem, category: "preferences")
    static let ui = OSLog(subsystem: subsystem, category: "ui")
    static let fileSystem = OSLog(subsystem: subsystem, category: "filesystem")
    static let general = OSLog(subsystem: subsystem, category: "general")
    
    /// Log levels for different types of messages
    enum Level {
        case debug
        case info
        case warning
        case error
        case fault
        
        fileprivate var osLogType: OSLogType {
            switch self {
            case .debug: return .debug
            case .info: return .info
            case .warning: return .error
            case .error: return .error
            case .fault: return .fault
            }
        }
    }
    
    /// Log a message with the specified level and category
    static func log(_ message: String, level: Level = .info, category: OSLog = general, error: Error? = nil) {
        var logMessage = message
        if let error = error {
            logMessage += " Error: \(error.localizedDescription)"
        }
        
        os_log("%{public}@", log: category, type: level.osLogType, logMessage)
        
        #if DEBUG
        // In debug builds, also print to console for easier debugging
        let categoryString = String(describing: category).components(separatedBy: " ").last ?? "general"
        let levelString = String(describing: level).uppercased()
        print("[\(categoryString)] \(levelString): \(logMessage)")
        #endif
    }
    
    /// Log an error with stack trace
    static func logError(_ error: Error, message: String? = nil, category: OSLog = general) {
        let errorMessage = message ?? "An error occurred"
        let fullMessage = "\(errorMessage): \(error.localizedDescription)"
        
        // Cast to NSError for additional error details
        let nsError = error as NSError
        let userInfo = nsError.userInfo
        
        log(fullMessage, level: .error, category: category)
        log("Error Code: \(nsError.code)", level: .error, category: category)
        log("Error Domain: \(nsError.domain)", level: .error, category: category)
        if !userInfo.isEmpty {
            log("User Info: \(userInfo)", level: .error, category: category)
        }
    }
    
    /// Log app launch with system information
    static func logAppLaunch() {
        let osVersion = ProcessInfo.processInfo.operatingSystemVersionString
        let deviceName = Host.current().localizedName ?? "Unknown Device"
        let appVersion = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "Unknown Version"
        let buildNumber = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "Unknown Build"
        
        log("App Launched", level: .info, category: general)
        log("OS Version: \(osVersion)", level: .debug, category: general)
        log("Device: \(deviceName)", level: .debug, category: general)
        log("App Version: \(appVersion) (\(buildNumber))", level: .debug, category: general)
    }
} 