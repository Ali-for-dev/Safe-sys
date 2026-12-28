import CoreLocation
import Foundation
import UIKit

enum LocationPermissionState: Equatable {
    case notDetermined
    case restricted
    case denied
    case authorizedWhenInUse
    case authorizedAlways

    var isAuthorized: Bool {
        self == .authorizedWhenInUse || self == .authorizedAlways
    }

    var label: String {
        switch self {
        case .notDetermined: return "Autorisation non demandée"
        case .restricted: return "Accès restreint par le système"
        case .denied: return "Accès refusé"
        case .authorizedWhenInUse: return "Autorisée en utilisation"
        case .authorizedAlways: return "Autorisée en permanence"
        }
    }
}

/// Gère les autorisations système de manière progressive et transparente.
@MainActor
final class PermissionManager: NSObject, ObservableObject {
    @Published private(set) var locationPermission: LocationPermissionState = .notDetermined

    private let manager: CLLocationManager

    override init() {
        self.manager = CLLocationManager()
        super.init()
        self.manager.delegate = self
        self.locationPermission = Self.mapStatus(manager.authorizationStatus)
    }

    func refreshStatus() {
        locationPermission = Self.mapStatus(manager.authorizationStatus)
    }

    func requestWhenInUseLocation() {
        let status = manager.authorizationStatus
        if status == .notDetermined {
            manager.requestWhenInUseAuthorization()
        } else {
            refreshStatus()
        }
    }

    /// À appeler uniquement après obtention de `WhenInUse` lorsque l'utilisateur active le suivi continu.
    func requestAlwaysLocation() {
        let status = manager.authorizationStatus
        switch status {
        case .notDetermined:
            manager.requestWhenInUseAuthorization()
        case .authorizedWhenInUse:
            manager.requestAlwaysAuthorization()
        default:
            refreshStatus()
        }
    }

    func openAppSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        UIApplication.shared.open(url)
    }

    private nonisolated static func mapStatus(_ status: CLAuthorizationStatus) -> LocationPermissionState {
        switch status {
        case .notDetermined: return .notDetermined
        case .restricted: return .restricted
        case .denied: return .denied
        case .authorizedWhenInUse: return .authorizedWhenInUse
        case .authorizedAlways: return .authorizedAlways
        @unknown default: return .notDetermined
        }
    }
}

extension PermissionManager: CLLocationManagerDelegate {
    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let mapped = Self.mapStatus(manager.authorizationStatus)
        Task { @MainActor [weak self] in
            self?.locationPermission = mapped
        }
    }
}
