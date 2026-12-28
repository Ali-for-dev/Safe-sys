import Foundation
import os

/// Journalisation structurée sans fuite de données sensibles en production.
enum AppLogger {
    private static let subsystem = Bundle.main.bundleIdentifier ?? "com.safetrack.app"

    static let location = os.Logger(subsystem: subsystem, category: "location")
    static let emergency = os.Logger(subsystem: subsystem, category: "emergency")
    static let security = os.Logger(subsystem: subsystem, category: "security")
    static let network = os.Logger(subsystem: subsystem, category: "network")
}
