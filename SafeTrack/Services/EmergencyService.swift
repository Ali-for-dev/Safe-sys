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

/// Gère la création, l'annulation, l'historique local et la synchronisation Firebase des alertes SOS.
@MainActor
final class EmergencyService: ObservableObject {
    @Published private(set) var emergencies: [Emergency] = []
    @Published private(set) var lastSyncError: String?

    private let store: EmergencyPersisting
    private let fallbackUserId: String
    private weak var firebaseService: FirebaseService?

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
        firebaseService: FirebaseService? = nil
    ) {
        self.fallbackUserId = userId
        let resolvedStore = store ?? UserDefaultsEmergencyStore()
        self.store = resolvedStore
        self.firebaseService = firebaseService
        self.emergencies = resolvedStore.loadHistory().sorted { $0.createdAt > $1.createdAt }
    }

    func attach(firebaseService: FirebaseService) {
        self.firebaseService = firebaseService
    }

    @discardableResult
    func triggerManualSOS(location: Location?) -> Emergency {
        let validLocation = (location?.isValidCoordinate == true) ? location : nil
        let effectiveUserId = firebaseService?.currentUserId ?? fallbackUserId

        let emergency = Emergency(
            eventId: UUID().uuidString,
            userId: effectiveUserId,
            eventType: .manualSOS,
            certainty: .userConfirmed,
            status: .savedLocallyOffline,
            latitude: validLocation?.latitude,
            longitude: validLocation?.longitude,
            accuracy: validLocation?.accuracy,
            locationTimestamp: validLocation?.timestamp,
            createdAt: Date(),
            acknowledged: false,
            acknowledgedBy: nil,
            acknowledgedAt: nil,
            notes: validLocation == nil
                ? "Position GPS indisponible au moment du déclenchement."
                : "Alerte enregistrée localement."
        )

        emergencies.insert(emergency, at: 0)
        store.saveHistory(emergencies)
        lastSyncError = nil
        AppLogger.emergency.notice("SOS manuel créé : \(emergency.eventId, privacy: .public)")

        if let firebaseService, firebaseService.isConfigured, firebaseService.isAuthenticated {
            Task { [weak self] in
                await self?.syncEmergencyToCloud(emergency, via: firebaseService)
            }
        }

        return emergency
    }

    func cancelEmergency(eventId: String) {
        guard let index = emergencies.firstIndex(where: { $0.eventId == eventId }) else { return }
        emergencies[index].status = .cancelled
        emergencies[index].notes = "Annulée par l'utilisateur."
        store.saveHistory(emergencies)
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
            if let index = emergencies.firstIndex(where: { $0.eventId == emergency.eventId }) {
                emergencies[index] = synced
                store.saveHistory(emergencies)
            }
            lastSyncError = nil
        } catch {
            lastSyncError = "Synchronisation cloud impossible : \(error.localizedDescription)"
            AppLogger.emergency.error("Échec sync SOS Firebase : \(error.localizedDescription, privacy: .public)")
        }
    }
}
