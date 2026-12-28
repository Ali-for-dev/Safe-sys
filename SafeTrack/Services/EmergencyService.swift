import Foundation

@MainActor
protocol EmergencyPersisting {
    func loadHistory() -> [Emergency]
    func saveHistory(_ emergencies: [Emergency])
}

struct UserDefaultsEmergencyStore: EmergencyPersisting {
    private let defaults: UserDefaults
    private let key: String

    init(defaults: UserDefaults = .standard, key: String = Constants.Storage.emergencyHistoryKey) {
        self.defaults = defaults
        self.key = key
    }

    func loadHistory() -> [Emergency] {
        guard let data = defaults.data(forKey: key) else { return [] }
        return (try? JSONDecoder().decode([Emergency].self, from: data)) ?? []
    }

    func saveHistory(_ emergencies: [Emergency]) {
        guard let data = try? JSONEncoder().encode(emergencies) else { return }
        defaults.set(data, forKey: key)
    }
}

/// Gère la création, l'annulation, l'historique local et la synchronisation résiliente des alertes SOS.
@MainActor
final class EmergencyService: ObservableObject {
    @Published private(set) var emergencies: [Emergency] = []
    @Published private(set) var lastSyncError: String?

    private let store: EmergencyPersisting
    private let fallbackUserId: String
    private weak var firebaseService: FirebaseService?
    private weak var offlineQueue: OfflineSyncQueue?

    var activeEmergency: Emergency? {
        emergencies.first {
            $0.status == .pendingConfirmation ||
            $0.status == .savedLocallyOffline ||
            $0.status == .dispatchedPendingAck ||
            $0.status == .acknowledged
        }
    }

    init(
        userId: String = Constants.App.localUserId,
        store: EmergencyPersisting? = nil,
        firebaseService: FirebaseService? = nil,
        offlineQueue: OfflineSyncQueue? = nil
    ) {
        self.fallbackUserId = userId
        let resolvedStore = store ?? UserDefaultsEmergencyStore()
        self.store = resolvedStore
        self.firebaseService = firebaseService
        self.offlineQueue = offlineQueue
        self.emergencies = resolvedStore.loadHistory().sorted { $0.createdAt > $1.createdAt }
    }

    func attach(firebaseService: FirebaseService, offlineQueue: OfflineSyncQueue? = nil) {
        self.firebaseService = firebaseService
        self.offlineQueue = offlineQueue
    }

    @discardableResult
    func triggerManualSOS(location: Location?) -> Emergency {
        createAndDispatchEmergency(
            eventType: .manualSOS,
            certainty: .userConfirmed,
            location: location,
            notes: nil
        )
    }

    @discardableResult
    func triggerAutoFallEmergency(
        location: Location?,
        certainty: EmergencyCertainty,
        notes: String
    ) -> Emergency {
        createAndDispatchEmergency(
            eventType: .autoFallDetected,
            certainty: certainty,
            location: location,
            notes: notes
        )
    }

    private func createAndDispatchEmergency(
        eventType: EmergencyEventType,
        certainty: EmergencyCertainty,
        location: Location?,
        notes: String?
    ) -> Emergency {
        let validLocation = (location?.isValidCoordinate == true) ? location : nil
        let effectiveUserId = firebaseService?.currentUserId ?? fallbackUserId
        let defaultNote = validLocation == nil
            ? "Position GPS indisponible au moment du déclenchement."
            : "Alerte enregistrée localement."

        let emergency = Emergency(
            eventId: UUID().uuidString,
            userId: effectiveUserId,
            eventType: eventType,
            certainty: certainty,
            status: .savedLocallyOffline,
            latitude: validLocation?.latitude,
            longitude: validLocation?.longitude,
            accuracy: validLocation?.accuracy,
            locationTimestamp: validLocation?.timestamp,
            createdAt: Date(),
            acknowledged: false,
            acknowledgedBy: nil,
            acknowledgedAt: nil,
            notes: notes ?? defaultNote
        )

        emergencies.insert(emergency, at: 0)
        store.saveHistory(emergencies)
        lastSyncError = nil
        AppLogger.emergency.notice("Événement d'urgence créé (\(eventType.rawValue, privacy: .public)) : \(emergency.eventId, privacy: .public)")

        if let firebaseService, firebaseService.isConfigured, firebaseService.isAuthenticated {
            Task { [weak self] in
                await self?.syncEmergencyToCloud(emergency, via: firebaseService)
            }
        } else {
            offlineQueue?.enqueueEmergency(emergency)
        }

        return emergency
    }

    func markEmergencySynced(_ synced: Emergency) {
        if let index = emergencies.firstIndex(where: { $0.eventId == synced.eventId }) {
            emergencies[index] = synced
            store.saveHistory(emergencies)
        }
    }

    func cancelEmergency(eventId: String) {
        guard let index = emergencies.firstIndex(where: { $0.eventId == eventId }) else { return }
        emergencies[index].status = .cancelled
        emergencies[index].notes = "Annulée par l'utilisateur."
        store.saveHistory(emergencies)
        offlineQueue?.removeEmergency(eventId: eventId)
        AppLogger.emergency.info("Alerte annulée : \(eventId, privacy: .public)")

        if let firebaseService, firebaseService.isConfigured, firebaseService.isAuthenticated {
            Task {
                try? await firebaseService.updateEmergencyStatus(eventId: eventId, status: .cancelled)
            }
        }
    }

    func resolveEmergency(eventId: String) {
        guard let index = emergencies.firstIndex(where: { $0.eventId == eventId }) else { return }
        emergencies[index].status = .resolved
        store.saveHistory(emergencies)
        offlineQueue?.removeEmergency(eventId: eventId)

        if let firebaseService, firebaseService.isConfigured, firebaseService.isAuthenticated {
            Task {
                try? await firebaseService.updateEmergencyStatus(eventId: eventId, status: .resolved)
            }
        }
    }

    func clearHistory() {
        emergencies.removeAll()
        store.saveHistory(emergencies)
    }

    private func syncEmergencyToCloud(_ emergency: Emergency, via firebaseService: FirebaseService) async {
        do {
            let synced = try await firebaseService.createEmergency(emergency)
            markEmergencySynced(synced)
            offlineQueue?.removeEmergency(eventId: emergency.eventId)
            lastSyncError = nil
        } catch {
            offlineQueue?.enqueueEmergency(emergency)
            lastSyncError = "Mise en file hors-ligne : \(error.localizedDescription)"
            AppLogger.emergency.error("Échec sync SOS Firebase (mis en file) : \(error.localizedDescription, privacy: .public)")
        }
    }
}
