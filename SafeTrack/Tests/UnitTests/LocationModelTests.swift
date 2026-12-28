import XCTest
@testable import SafeTrack

final class LocationModelTests: XCTestCase {
    func testFreshnessClassification() {
        let now = Date()

        let liveLocation = Location(
            userId: "u1",
            latitude: 48.8566,
            longitude: 2.3522,
            accuracy: 8,
            timestamp: now.addingTimeInterval(-20)
        )
        XCTAssertEqual(liveLocation.freshness(relativeTo: now), .live)
        XCTAssertEqual(liveLocation.accuracyQuality, .high)

        let recentLocation = Location(
            userId: "u1",
            latitude: 48.8566,
            longitude: 2.3522,
            accuracy: 30,
            timestamp: now.addingTimeInterval(-120)
        )
        XCTAssertEqual(recentLocation.freshness(relativeTo: now), .recent)
        XCTAssertEqual(recentLocation.accuracyQuality, .moderate)

        let staleLocation = Location(
            userId: "u1",
            latitude: 48.8566,
            longitude: 2.3522,
            accuracy: 120,
            timestamp: now.addingTimeInterval(-600)
        )
        XCTAssertEqual(staleLocation.freshness(relativeTo: now), .stale)
        XCTAssertEqual(staleLocation.accuracyQuality, .low)
    }

    func testInvalidAccuracyMarksCoordinateInvalid() {
        let invalid = Location(
            userId: "u1",
            latitude: 48.8566,
            longitude: 2.3522,
            accuracy: -1
        )
        XCTAssertFalse(invalid.isValidCoordinate)
        XCTAssertEqual(invalid.accuracyQuality, .invalid)
    }
}
