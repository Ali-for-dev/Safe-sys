import Combine
import Foundation

enum SystemOperationalState {
    case activeSOS
    case localOnlyPhase1
    case gpsUnavailable
    case offline

    var title: String {
        switch self {
        case .activeSOS: return "Alerte SOS active"
        case .localOnlyPhase1: return "Prototype local (Phase 1)"
        case .gpsUnavailable: return "Localisation indisponible"
        case .offline: return "Hors ligne — transmission impossible"
        }
    }

    var detail: String {
        switch self {
        case .activeSOS:
            return "Un événement SOS est actuellement ouvert."
        case .localOnlyPhase1:
            return "GPS local opérationnel. L'envoi aux proches sera activé en Phase 2 (Firebase)."
        case .gpsUnavailable:
            return "Autorisez ou activez le GPS pour acquérir votre position."
        case .offline:
            return "Aucune connexion réseau détectée ; les alertes restent en attente locale."
        }
    }
}

@MainActor
final class DashboardViewModel: ObservableObject {
    @Published private(set) var locationPermission: LocationPermissionState = .notDetermined
    @Published private(set) var currentLocation: Location?
    @Published private(set) var isGPSUpdating: Bool = false
    @Published private(set) var locationError: String?
    @Published private(set) var connectivityStatus: ConnectivityStatus = .offline
    @Published private(set) var networkInterface: String = "Inconnue"
    @Published private(set) var batteryLevel: Double = -1
    @Published private(set) var isLowPowerMode: Bool = false
    @Published private(set) var activeEmergency: Emergency?

    let permissionManager: PermissionManager
    let locationService: LocationService
    let connectivityService: ConnectivityService
    let emergencyService: EmergencyService

    private var cancellables = Set<AnyCancellable>()

    init(
        permissionManager: PermissionManager,
        locationService: LocationService,
        connectivityService: ConnectivityService,
        emergencyService: EmergencyService
    ) {
        self.permissionManager = permissionManager
        self.locationService = locationService
        self.connectivityService = connectivityService
        self.emergencyService = emergencyService

        bindSources()
    }

    var operationalState: SystemOperationalState {
        if activeEmergency != nil {
            return .activeSOS
        }
        if !locationPermission.isAuthorized || currentLocation == nil {
            return .gpsUnavailable
        }
        if connectivityStatus == .offline {
            return .offline
        }
        return .localOnlyPhase1
    }

    var batteryText: String {
        guard batteryLevel >= 0 else { return "Inconnu" }
        let percent = Int((batteryLevel * 100).rounded())
        return isLowPowerMode ? "\(percent) % (Éco)" : "\(percent) %"
    }

    func requestLocationAndStart() {
        if locationPermission == .notDetermined {
            permissionManager.requestWhenInUseLocation()
        } else if locationPermission.isAuthorized {
            locationService.startUpdating()
        } else {
            permissionManager.openAppSettings()
        }
    }

    func toggleGPS() {
        if isGPSUpdating {
            locationService.stopUpdating()
        } else if locationPermission.isAuthorized {
            locationService.startUpdating()
        } else {
            requestLocationAndStart()
        }
    }

    private func bindSources() {
        permissionManager.$locationPermission
            .sink { [weak self] state in
                self?.locationPermission = state
                if state.isAuthorized && self?.locationService.isUpdating == false {
                    self?.locationService.startUpdating()
                }
            }
            .store(in: &cancellables)

        locationService.$currentLocation
            .assign(to: &$currentLocation)
        locationService.$isUpdating
            .assign(to: &$isGPSUpdating)
        locationService.$lastErrorMessage
            .assign(to: &$locationError)

        connectivityService.$connectivityStatus
            .assign(to: &$connectivityStatus)
        connectivityService.$interfaceDescription
            .assign(to: &$networkInterface)
        connectivityService.$batteryLevel
            .assign(to: &$batteryLevel)
        connectivityService.$isLowPowerModeEnabled
            .assign(to: &$isLowPowerMode)

        emergencyService.$emergencies
            .map { list in
                list.first {
                    $0.status == .pendingConfirmation ||
                    $0.status == .savedLocallyOffline ||
                    $0.status == .dispatchedPendingAck
                }
            }
            .assign(to: &$activeEmergency)
    }
}
