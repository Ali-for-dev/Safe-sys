import Foundation

/// État de connectivité réseau de l'appareil.
enum ConnectivityStatus: String, Codable, Equatable, Sendable {
    case online = "online"
    case constrained = "constrained"
    case offline = "offline"

    var label: String {
        switch self {
        case .online: return "Connecté"
        case .constrained: return "Connexion limitée"
        case .offline: return "Hors ligne"
        }
    }
}

/// Type d'appareil surveillé (extensible ultérieurement vers un module externe).
enum DeviceType: String, Codable, Equatable, Sendable {
    case iPhone = "iphone"
    case externalTracker = "external_tracker"
}

/// État matériel de l'appareil (aligné avec la collection Firestore `devices`).
struct Device: Identifiable, Codable, Equatable, Sendable {
    var id: String { deviceId }
    let deviceId: String
    let userId: String
    var batteryLevel: Double          // 0.0 ... 1.0, ou -1 si inconnu
    var isLowPowerModeEnabled: Bool
    var connectivityStatus: ConnectivityStatus
    var lastUpdate: Date
    let deviceType: DeviceType

    var batteryPercentageText: String {
        guard batteryLevel >= 0 else { return "Inconnu" }
        return "\(Int((batteryLevel * 100).rounded())) %"
    }
}
