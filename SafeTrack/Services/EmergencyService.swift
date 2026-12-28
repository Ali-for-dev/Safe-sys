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

/// Gère la création, l'annulation et l'historique local des alertes SOS (Phase 1 hors backend).
@MainActor
final class EmergencyService: ObservableObject {
    @Published private(set) var emergencies: [Emergency] = []

    private let store: EmergencyPersisting
    private let userId: String

    var activeEmergency: Emergency? {
        emergencies.first {
            $0.status == .pendingConfirmation ||
            $0.status == .savedLocallyOffline ||
            $0.status == .dispatchedPendingAck
        }
    }

    init(
        userId: String = Constants.App.localUserId,
        store: EmergencyPersisting? = nil
    ) {
        self.userId = userId
        let resolvedStore = store ?? UserDefaultsEmergencyStore()
        self.store = resolvedStore
        self.emergencies = resolvedStore.loadHistory().sorted { $0.createdAt > $1.createdAt }
    }

    @discardableResult
    func triggerManualSOS(location: Location?) -> Emergency {
        let validLocation = (location?.isValidCoordinate == true) ? location : nil
        let emergency = Emergency(
            eventId: UUID().uuidString,
            userId: userId,
            eventType: .manualSOS,
            certainty: .userConfirmed,
            // En Phase 1, aucun backend n'est connecté : on affiche honnêtement le statut local.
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
                : "Alerte créée localement (Phase 1 — synchronisation backend en Phase 2)."
        )

        emergencies.insert(emergency, at: 0)
        store.saveHistory(emergencies)
        AppLogger.emergency.notice("SOS manuel enregistré localement : \(emergency.eventId, privacy: .public)")
        return emergency
    }

    func cancelEmergency(eventId: String) {
        guard let index = emergencies.firstIndex(where: { $0.eventId == eventId }) else { return }
        emergencies[index].status = .cancelled
        emergencies[index].notes = "Annulée par l'utilisateur."
        store.saveHistory(emergencies)
        AppLogger.emergency.info("Alerte annulée : \(eventId, privacy: .public)")
    }

    func resolveEmergency(eventId: String) {
        guard let index = emergencies.firstIndex(where: { $0.eventId == eventId }) else { return }
        emergencies[index].status = .resolved
        store.saveHistory(emergencies)
    }

    func clearHistory() {
        emergencies.removeAll()
        store.saveHistory(emergencies)
    }
}
