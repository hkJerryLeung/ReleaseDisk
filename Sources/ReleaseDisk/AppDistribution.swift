import AppKit
import Foundation

enum AppDistribution {
    #if APP_STORE
    static let allowsProcessTermination = false
    static let usesAppStoreUpdates = true
    #else
    static let allowsProcessTermination = true
    static let usesAppStoreUpdates = false
    #endif

    @MainActor
    static func openFullDiskAccessSettings() {
        let candidates = [
            "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_AllFiles",
            "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles"
        ]

        for candidate in candidates {
            if let url = URL(string: candidate),
               NSWorkspace.shared.open(url)
            {
                return
            }
        }
    }
}
