import XCTest
@testable import SafeTrack

@MainActor
private final class InMemoryEmergencyStore: EmergencyPersisting {
    var stored: [Emergency] = []

    func loadHistory() -> [Emergency] {
        stored
    }

    func saveHistory(_ emergencies: [Emergency]) {
        stored = emergencies
    }
}

@MainActor
private final class MockLocationProvider: LocationProviding {
    var currentLocation: Location?
    var isUpdating: Bool = false
    var precisionMode: LocationPrecisionMode = .balanced
    var lastErrorMessage: String?

    func startUpdating() { isUpdating = true }
    func stopUpdating() { isUpdating = false }
    func requestSingleUpdate() {}
}

@MainActor
final class EmergencyFlowTests: XCTestCase {
    func testManualSOSSavesLocallyWithValidLocationAndUnacknowledgedState() {
        let store = InMemoryEmergencyStore()
        let service = EmergencyService(userId: "user-test", store: store)
        let provider = MockLocationProvider()
        provider.currentLocation = Location(
            userId: "user-test",
            latitude: 48.8566,
            longitude: 2.3522,
            accuracy: 10
        )

        let viewModel = EmergencyViewModel(emergencyService: service, locationProvider: provider)
        viewModel.confirmImmediately()

        XCTAssertEqual(service.emergencies.count, 1)
        let created = service.emergencies[0]
        XCTAssertEqual(created.eventType, .manualSOS)
        XCTAssertEqual(created.certainty, .userConfirmed)
        XCTAssertEqual(created.status, .savedLocallyOffline)
        XCTAssertFalse(created.acknowledged)
        XCTAssertTrue(created.hasKnownLocation)
    }

    func testManualSOSWithoutGPSStillCreatesEmergencySafely() {
        let store = InMemoryEmergencyStore()
        let service = EmergencyService(userId: "user-test", store: store)
        let provider = MockLocationProvider()
        provider.currentLocation = nil

        let viewModel = EmergencyViewModel(emergencyService: service, locationProvider: provider)
        viewModel.confirmImmediately()

        XCTAssertEqual(service.emergencies.count, 1)
        XCTAssertFalse(service.emergencies[0].hasKnownLocation)
        XCTAssertNil(service.emergencies[0].latitude)
    }

    func testCancelActiveEmergencyUpdatesStatusAndClearsActivePhase() {
        let store = InMemoryEmergencyStore()
        let service = EmergencyService(userId: "user-test", store: store)
        let provider = MockLocationProvider()

        let viewModel = EmergencyViewModel(emergencyService: service, locationProvider: provider)
        viewModel.confirmImmediately()
        XCTAssertNotNil(service.activeEmergency)

        viewModel.cancelActiveEmergency()

        XCTAssertNil(service.activeEmergency)
        XCTAssertEqual(service.emergencies.first?.status, .cancelled)
        XCTAssertEqual(viewModel.phase, .idle)
    }
}
