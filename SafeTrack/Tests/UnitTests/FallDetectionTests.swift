import XCTest
@testable import SafeTrack

@MainActor
private final class MockMotionProvider: MotionProviding {
    var isMonitoring: Bool = false
    var isSensorAvailable: Bool = true
    var sensorDescription: String = "Capteurs simulés"
    private var handler: (@MainActor (MotionSample) -> Void)?

    func startMonitoring(onSample: @escaping @MainActor (MotionSample) -> Void) {
        isMonitoring = true
        handler = onSample
    }

    func stopMonitoring() {
        isMonitoring = false
        handler = nil
    }

    func emit(_ sample: MotionSample) {
        handler?(sample)
    }
}

@MainActor
private final class MockFallLocationProvider: LocationProviding {
    var currentLocation: Location? = Location(userId: "u1", latitude: 48.8566, longitude: 2.3522, accuracy: 8)
    var isUpdating: Bool = true
    var precisionMode: LocationPrecisionMode = .high
    var lastErrorMessage: String?
    func startUpdating() {}
    func stopUpdating() {}
    func requestSingleUpdate() {}
}

@MainActor
private final class InMemoryFallEmergencyStore: EmergencyPersisting {
    var stored: [Emergency] = []
    func loadHistory() -> [Emergency] { stored }
    func saveHistory(_ emergencies: [Emergency]) { stored = emergencies }
}

@MainActor
final class FallDetectionTests: XCTestCase {
    private func makeSubject(isEnabled: Bool = true) -> (
        manager: EmergencyDetectionManager,
        motion: MockMotionProvider,
        emergencyService: EmergencyService
    ) {
        let motion = MockMotionProvider()
        let store = InMemoryFallEmergencyStore()
        let emergencyService = EmergencyService(userId: "u1", store: store)
        let location = MockFallLocationProvider()
        let config = FallDetectionConfig(
            isEnabled: isEnabled,
            impactThresholdG: 2.6,
            orientationDeltaDegrees: 45.0,
            stillnessWindowSeconds: 6.0,
            stillnessMaxUserAccelG: 0.25,
            confirmationTimeoutSeconds: 15,
            cooldownSeconds: 30.0
        )
        let manager = EmergencyDetectionManager(
            motionService: motion,
            emergencyService: emergencyService,
            locationProvider: location,
            initialConfig: config
        )
        return (manager, motion, emergencyService)
    }

    func testProlongedStillnessAloneNeverTriggersFallDetection() {
        let (manager, motion, service) = makeSubject()
        let baseTime = Date()

        for offset in stride(from: 0.0, through: 120.0, by: 1.0) {
            motion.emit(
                MotionSample(
                    timestamp: baseTime.addingTimeInterval(offset),
                    totalAccelerationG: 1.0,
                    userAccelerationG: 0.02,
                    gravityX: 0.0,
                    gravityY: -1.0,
                    gravityZ: 0.0,
                    rotationRateRadPerSec: 0.0
                )
            )
        }

        XCTAssertEqual(manager.state, .monitoring)
        XCTAssertTrue(service.emergencies.isEmpty)
    }

    func testImpactWithoutOrientationChangeIsIgnoredAsFalsePositive() {
        let (manager, motion, service) = makeSubject()
        let baseTime = Date()

        // État vertical initial.
        motion.emit(MotionSample(timestamp: baseTime, totalAccelerationG: 1.0, userAccelerationG: 0.05, gravityX: 0, gravityY: -1, gravityZ: 0, rotationRateRadPerSec: 0))
        // Impact fort sans changement d'orientation (ex. téléphone posé fermement à plat / choc vertical).
        motion.emit(MotionSample(timestamp: baseTime.addingTimeInterval(1), totalAccelerationG: 3.1, userAccelerationG: 2.1, gravityX: 0, gravityY: -1, gravityZ: 0, rotationRateRadPerSec: 0.2))
        // Immobilité prolongée ensuite, même orientation.
        motion.emit(MotionSample(timestamp: baseTime.addingTimeInterval(8), totalAccelerationG: 1.0, userAccelerationG: 0.02, gravityX: 0, gravityY: -1, gravityZ: 0, rotationRateRadPerSec: 0))

        XCTAssertEqual(manager.state, .monitoring)
        XCTAssertTrue(service.emergencies.isEmpty)
    }

    func testFallSequenceEntersConfirmationAndUserCanCancelFalsePositive() {
        let (manager, motion, service) = makeSubject()
        let baseTime = Date()

        // 1. Téléphone vertical.
        motion.emit(MotionSample(timestamp: baseTime, totalAccelerationG: 1.0, userAccelerationG: 0.04, gravityX: 0, gravityY: -1, gravityZ: 0, rotationRateRadPerSec: 0.1))
        // 2. Impact brutal > 2.6 G.
        motion.emit(MotionSample(timestamp: baseTime.addingTimeInterval(1), totalAccelerationG: 3.2, userAccelerationG: 2.4, gravityX: 0.2, gravityY: -0.9, gravityZ: 0.3, rotationRateRadPerSec: 4.0))
        // 3. Basculement d'orientation (~90°) + immobilité de 7 secondes.
        motion.emit(MotionSample(timestamp: baseTime.addingTimeInterval(2), totalAccelerationG: 1.0, userAccelerationG: 0.05, gravityX: 1.0, gravityY: 0.0, gravityZ: 0.0, rotationRateRadPerSec: 0.05))
        motion.emit(MotionSample(timestamp: baseTime.addingTimeInterval(9), totalAccelerationG: 1.0, userAccelerationG: 0.03, gravityX: 1.0, gravityY: 0.0, gravityZ: 0.0, rotationRateRadPerSec: 0.01))

        guard case .awaitingUserConfirmation = manager.state else {
            return XCTFail("Attendait .awaitingUserConfirmation, reçu \(manager.state)")
        }

        manager.confirmUserIsSafe()
        XCTAssertEqual(manager.state, .monitoring)
        XCTAssertTrue(service.emergencies.isEmpty)
    }

    func testUnconfirmedFallTimeoutTriggersAutoEmergency() {
        let (manager, motion, service) = makeSubject()
        let baseTime = Date()

        motion.emit(MotionSample(timestamp: baseTime, totalAccelerationG: 1.0, userAccelerationG: 0.04, gravityX: 0, gravityY: -1, gravityZ: 0, rotationRateRadPerSec: 0.1))
        motion.emit(MotionSample(timestamp: baseTime.addingTimeInterval(1), totalAccelerationG: 3.4, userAccelerationG: 2.5, gravityX: 0.3, gravityY: -0.9, gravityZ: 0.2, rotationRateRadPerSec: 5.0))
        motion.emit(MotionSample(timestamp: baseTime.addingTimeInterval(2), totalAccelerationG: 1.0, userAccelerationG: 0.04, gravityX: 0.0, gravityY: 0.0, gravityZ: 1.0, rotationRateRadPerSec: 0.02))
        motion.emit(MotionSample(timestamp: baseTime.addingTimeInterval(9), totalAccelerationG: 1.0, userAccelerationG: 0.02, gravityX: 0.0, gravityY: 0.0, gravityZ: 1.0, rotationRateRadPerSec: 0.01))

        manager.handleConfirmationTimeoutForTesting()

        XCTAssertEqual(service.emergencies.count, 1)
        let created = service.emergencies[0]
        XCTAssertEqual(created.eventType, .autoFallDetected)
        XCTAssertEqual(created.certainty, .autoDetected)
        XCTAssertEqual(created.status, .savedLocallyOffline)
    }
}
