import Foundation

enum Constants {
    enum App {
        static let name = "SafeTrack"
        static let localUserId = "local-user-phase1"
    }

    enum Location {
        static let liveThresholdSeconds: TimeInterval = 60
        static let staleThresholdSeconds: TimeInterval = 300
        static let highAccuracyMeters: Double = 15
        static let moderateAccuracyMeters: Double = 50
        static let defaultMapSpanDelta: Double = 0.008
    }

    enum SOS {
        static let holdDurationSeconds: TimeInterval = 2.0
        static let cancellationWindowSeconds: Int = 5
    }

    enum Storage {
        static let emergencyHistoryKey = "safetrack.phase1.emergencyHistory"
        static let locationPrecisionModeKey = "safetrack.phase1.locationPrecisionMode"
    }
}
