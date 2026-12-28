import Foundation

struct OfflineQueuePayload: Codable {
    var pendingLocations: [Location]
    var pendingEmergencies: [Emergency]
}

@MainActor
protocol CloudSyncTransport {
    func sendLocation(_ location: Location) async throws
    func sendEmergency(_ emergency: Emergency) async throws -> Emergency
}

/// File d'attente persistante locale (États B et C) pour résilience hors-ligne et purge RGPD.
@MainActor
final class OfflineSyncQueue: ObservableObject {
    @Published private(set) var pendingLocationsCount: Int = 0
    @Published private(set) var pendingEmergenciesCount: Int = 0
    @Published private(set) var isFlushing: Bool = false
    @Published private(set) var lastSyncDate: Date?

    private let fileURL: URL
    private let maxLocationsCount: Int
    private let retentionSeconds: TimeInterval
    private var payload: OfflineQueuePayload

    init(
        storageDirectory: URL? = nil,
        maxLocationsCount: Int = 100,
        retentionSeconds: TimeInterval = 24 * 3600
    ) {
        let baseDir = storageDirectory ?? FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)
            .first ?? FileManager.default.temporaryDirectory

        self.fileURL = baseDir.appendingPathComponent("safetrack_offline_queue.json")
        self.maxLocationsCount = maxLocationsCount
        self.retentionSeconds = retentionSeconds
        self.payload = OfflineQueuePayload(pendingLocations: [], pendingEmergencies: [])

        loadFromDisk()
        pruneExpiredLocations()
    }

    func enqueueLocation(_ location: Location) {
        guard location.isValidCoordinate else { return }
        if payload.pendingLocations.contains(where: { $0.locationId == location.locationId }) {
            return
        }
        payload.pendingLocations.append(location)
        if payload.pendingLocations.count > maxLocationsCount {
            payload.pendingLocations.removeFirst(payload.pendingLocations.count - maxLocationsCount)
        }
        persistAndPublish()
    }

    func enqueueEmergency(_ emergency: Emergency) {
        if let existingIndex = payload.pendingEmergencies.firstIndex(where: { $0.eventId == emergency.eventId }) {
            payload.pendingEmergencies[existingIndex] = emergency
        } else {
            payload.pendingEmergencies.append(emergency)
        }
        persistAndPublish()
    }

    func removeEmergency(eventId: String) {
        payload.pendingEmergencies.removeAll { $0.eventId == eventId }
        persistAndPublish()
    }

    @discardableResult
    func flush(
        using transport: CloudSyncTransport,
        onEmergencySynced: ((Emergency) -> Void)? = nil
    ) async -> Int {
        guard !isFlushing else { return 0 }
        pruneExpiredLocations()
        guard !payload.pendingEmergencies.isEmpty || !payload.pendingLocations.isEmpty else {
            return 0
        }

        isFlushing = true
        defer { isFlushing = false }

        var syncedCount = 0

        // 1. Priorité absolue aux alertes SOS en attente.
        var remainingEmergencies: [Emergency] = []
        for index in payload.pendingEmergencies.indices {
            let item = payload.pendingEmergencies[index]
            do {
                let synced = try await transport.sendEmergency(item)
                onEmergencySynced?(synced)
                syncedCount += 1
            } catch {
                remainingEmergencies.append(contentsOf: payload.pendingEmergencies[index...])
                AppLogger.network.error("Échec flush SOS hors-ligne : \(error.localizedDescription, privacy: .public)")
                break
            }
        }
        payload.pendingEmergencies = remainingEmergencies

        // 2. Positions GPS conservées hors-ligne.
        var remainingLocations: [Location] = []
        for index in payload.pendingLocations.indices {
            let item = payload.pendingLocations[index]
            do {
                try await transport.sendLocation(item)
                syncedCount += 1
            } catch {
                remainingLocations.append(contentsOf: payload.pendingLocations[index...])
                AppLogger.network.error("Échec flush position hors-ligne : \(error.localizedDescription, privacy: .public)")
                break
            }
        }
        payload.pendingLocations = remainingLocations

        if syncedCount > 0 {
            lastSyncDate = Date()
        }
        persistAndPublish()
        return syncedCount
    }

    func pruneExpiredLocations(now: Date = Date()) {
        let cutoff = now.addingTimeInterval(-retentionSeconds)
        let beforeCount = payload.pendingLocations.count
        payload.pendingLocations.removeAll { $0.timestamp < cutoff }
        if payload.pendingLocations.count != beforeCount {
            persistAndPublish()
        }
    }

    private func loadFromDisk() {
        guard let data = try? Data(contentsOf: fileURL),
              let decoded = try? JSONDecoder().decode(OfflineQueuePayload.self, from: data) else {
            updateCounts()
            return
        }
        payload = decoded
        updateCounts()
    }

    private func persistAndPublish() {
        updateCounts()
        let dir = fileURL.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(payload) {
            try? data.write(to: fileURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        }
    }

    private func updateCounts() {
        pendingLocationsCount = payload.pendingLocations.count
        pendingEmergenciesCount = payload.pendingEmergencies.count
    }
}
