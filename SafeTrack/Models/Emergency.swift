import Foundation

/// Nature de l'événement déclencheur.
enum EmergencyEventType: String, Codable, Equatable, Sendable {
    case manualSOS = "manual_sos"
    case autoFallDetected = "auto_fall_detected"

    var displayTitle: String {
        switch self {
        case .manualSOS: return "SOS Manuel"
        case .autoFallDetected: return "Chute potentielle détectée"
        }
    }
}

/// Niveau de certitude exigé par le cahier des charges.
enum EmergencyCertainty: String, Codable, Equatable, Sendable {
    case userConfirmed = "user_confirmed"
    case autoDetected = "auto_detected"
    case uncertain = "uncertain"

    var label: String {
        switch self {
        case .userConfirmed: return "Confirmé par l'utilisateur"
        case .autoDetected: return "Détecté automatiquement"
        case .uncertain: return "Incertain"
        }
    }
}

/// Cycle de vie honnête d'une alerte (ne jamais afficher "reçue" sans accusé explicite).
enum EmergencyStatus: String, Codable, Equatable, Sendable {
    case pendingConfirmation = "pending_confirmation"
    case savedLocallyOffline = "saved_locally_offline"
    case dispatchedPendingAck = "dispatched_pending_ack"
    case acknowledged = "acknowledged"
    case cancelled = "cancelled"
    case resolved = "resolved"

    var label: String {
        switch self {
        case .pendingConfirmation: return "En attente de confirmation"
        case .savedLocallyOffline: return "Enregistrée localement (non transmise)"
        case .dispatchedPendingAck: return "Transmise — en attente d'accusé"
        case .acknowledged: return "Reçue et confirmée par un proche"
        case .cancelled: return "Annulée"
        case .resolved: return "Clôturée"
        }
    }
}

/// Événement d'urgence (aligné avec la collection Firestore `emergencies`).
struct Emergency: Identifiable, Codable, Equatable, Sendable {
    var id: String { eventId }
    let eventId: String
    let userId: String
    let eventType: EmergencyEventType
    let certainty: EmergencyCertainty
    var status: EmergencyStatus
    let latitude: Double?
    let longitude: Double?
    let accuracy: Double?
    let locationTimestamp: Date?
    let createdAt: Date
    var acknowledged: Bool
    var acknowledgedBy: String?
    var acknowledgedAt: Date?
    var notes: String?

    var hasKnownLocation: Bool {
        guard let latitude, let longitude else { return false }
        return Validators.isValidCoordinate(latitude: latitude, longitude: longitude)
    }
}
