import Combine
import Foundation

enum SystemOperationalState {
    case activeSOS
    case cloudProtected
    case localOnlyPhase1
    case gpsUnavailable
    case offline

    var title: String {
        switch self {
        case .activeSOS: return "Alerte SOS active"
        case .cloudProtected: return "Protection connectée active"
        case .localOnlyPhase1: return "Mode local uniquement"
        case .gpsUnavailable: return "Localisation indisponible"
        case .offline: return "Hors ligne — file locale active"
        }
    }

    var detail: String {
        switch self {
        case .activeSOS:
            return "Un événement SOS est actuellement ouvert."
        case .cloudProtected:
            return "Compte connecté et GPS opérationnel. Les alertes peuvent être transmises à vos proches."
        case .localOnlyPhase1:
            return "Connectez votre compte Firebase pour partager votre position et vos alertes."
        case .gpsUnavailable:
            return "Autorisez ou activez le GPS pour acquérir votre position."
        case .offline:
            return "Aucune connexion réseau : les positions et alertes sont mises en file d'attente locale et seront synchronisées dès le retour du réseau."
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
    @Published private(set) var isCloudReady: Bool = false
    @Published private(set) var isTrackingEnabled: Bool = false
    @Published private(set) var backgroundState: BackgroundProtectionState = .inactive
    @Published private(set) var pendingSyncCount: Int = 0
    @Published private(set) var fallDetectionState: FallDetectionState = .disabled

    let permissionManager: PermissionManager
    let locationService: LocationService
    let connectivityService: ConnectivityService
    let emergencyService: EmergencyService
    let firebaseService: FirebaseService?
    let backgroundLocationManager: BackgroundLocationManager?
    let offlineQueue: OfflineSyncQueue?
    let detectionManager: EmergencyDetectionManager?

    private var cancellables = Set<AnyCancellable>()

    init(
        permissionManager: PermissionManager,
        locationService: LocationService,
        connectivityService: ConnectivityService,
        emergencyService: EmergencyService,
        firebaseService: FirebaseService? = nil,
        backgroundLocationManager: BackgroundLocationManager? = nil,
        offlineQueue: OfflineSyncQueue? = nil,
        detectionManager: EmergencyDetectionManager? = nil
    ) {
        self.permissionManager = permissionManager
        self.locationService = locationService
        self.connectivityService = connectivityService
        self.emergencyService = emergencyService
        self.firebaseService = firebaseService
        self.backgroundLocationManager = backgroundLocationManager
        self.offlineQueue = offlineQueue
        self.detectionManager = detectionManager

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
        if isCloudReady {
            return .cloudProtected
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

    func toggleTrackingSharing(_ enabled: Bool) {
        guard let firebaseService else { return }
        Task {
            try? await firebaseService.setTrackingEnabled(enabled)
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

        if let firebaseService {
            firebaseService.$configurationState
                .combineLatest(firebaseService.$currentUserId)
                .map { config, uid in config == .configured && uid != nil }
                .assign(to: &$isCloudReady)

            firebaseService.$currentUserProfile
                .map { $0?.trackingEnabled ?? false }
                .assign(to: &$isTrackingEnabled)
        }

        if let backgroundLocationManager {
            backgroundLocationManager.$backgroundState
                .assign(to: &$backgroundState)
        }

        if let offlineQueue {
            offlineQueue.$pendingLocationsCount
                .combineLatest(offlineQueue.$pendingEmergenciesCount)
                .map { $0 + $1 }
                .assign(to: &$pendingSyncCount)
        }

        if let detectionManager {
            detectionManager.$state
                .assign(to: &$fallDetectionState)
        }
    }
}
