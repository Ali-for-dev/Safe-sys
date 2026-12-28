import XCTest
@testable import SafeTrack

@MainActor
private final class MockSyncTransport: CloudSyncTransport {
    var shouldFailLocations = false
    var shouldFailEmergencies = false
    var sentEmergencyIds: [String] = []
    var sentLocationIds: [String] = []

    func sendLocation(_ location: Location) async throws {
        if shouldFailLocations {
            throw URLError(.notConnectedToInternet)
        }
        sentLocationIds.append(location.locationId)
    }

    func sendEmergency(_ emergency: Emergency) async throws -> Emergency {
        if shouldFailEmergencies {
            throw URLError(.notConnectedToInternet)
        }
        sentEmergencyIds.append(emergency.eventId)
        var synced = emergency
        synced.status = .dispatchedPendingAck
        return synced
    }
}

@MainActor
final class OfflineSyncQueueTests: XCTestCase {
    private func makeTempDirectory() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("SafeTrackTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    func testQueuePersistsAndFlushesEmergenciesBeforeLocations() async throws {
        let dir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }

        let queue = OfflineSyncQueue(storageDirectory: dir)
        let loc = Location(userId: "u1", latitude: 48.8566, longitude: 2.3522, accuracy: 10)
        let emergency = Emergency(
            eventId: "e1",
            userId: "u1",
            eventType: .manualSOS,
            certainty: .userConfirmed,
            status: .savedLocallyOffline,
            latitude: 48.8566,
            longitude: 2.3522,
            accuracy: 10,
            locationTimestamp: Date(),
            createdAt: Date(),
            acknowledged: false,
            acknowledgedBy: nil,
            acknowledgedAt: nil,
            notes: nil
        )

        queue.enqueueLocation(loc)
        queue.enqueueEmergency(emergency)
        XCTAssertEqual(queue.pendingLocationsCount, 1)
        XCTAssertEqual(queue.pendingEmergenciesCount, 1)

        // Recharge depuis le disque pour vérifier la persistance.
        let reloaded = OfflineSyncQueue(storageDirectory: dir)
        XCTAssertEqual(reloaded.pendingLocationsCount, 1)
        XCTAssertEqual(reloaded.pendingEmergenciesCount, 1)

        let transport = MockSyncTransport()
        var syncedStatuses: [EmergencyStatus] = []
        let flushed = await reloaded.flush(using: transport) { synced in
            syncedStatuses.append(synced.status)
        }

        XCTAssertEqual(flushed, 2)
        XCTAssertEqual(transport.sentEmergencyIds, ["e1"])
        XCTAssertEqual(transport.sentLocationIds, [loc.locationId])
        XCTAssertEqual(syncedStatuses, [.dispatchedPendingAck])
        XCTAssertEqual(reloaded.pendingLocationsCount, 0)
        XCTAssertEqual(reloaded.pendingEmergenciesCount, 0)
    }

    func testFailedFlushRetainsPendingItemsForRetry() async throws {
        let dir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }

        let queue = OfflineSyncQueue(storageDirectory: dir)
        let loc = Location(userId: "u1", latitude: 48.8566, longitude: 2.3522, accuracy: 12)
        queue.enqueueLocation(loc)

        let transport = MockSyncTransport()
        transport.shouldFailLocations = true

        let flushed = await queue.flush(using: transport)
        XCTAssertEqual(flushed, 0)
        XCTAssertEqual(queue.pendingLocationsCount, 1)
    }

    func testPruneExpiredLocationsEnforcesRetentionWindow() throws {
        let dir = try makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }

        let now = Date()
        let queue = OfflineSyncQueue(storageDirectory: dir, retentionSeconds: 3600)
        let expired = Location(
            locationId: "old",
            userId: "u1",
            latitude: 48.8566,
            longitude: 2.3522,
            accuracy: 10,
            timestamp: now.addingTimeInterval(-7200)
        )
        let fresh = Location(
            locationId: "new",
            userId: "u1",
            latitude: 48.8566,
            longitude: 2.3522,
            accuracy: 10,
            timestamp: now.addingTimeInterval(-60)
        )

        queue.enqueueLocation(expired)
        queue.enqueueLocation(fresh)
        queue.pruneExpiredLocations(now: now)

        XCTAssertEqual(queue.pendingLocationsCount, 1)
    }
}
