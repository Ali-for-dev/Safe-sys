import Combine
import Foundation

enum BackgroundProtectionState: Equatable {
    case inactive
    case activeAlways
    case foregroundOnlyWarning
    case lowPowerAdaptive

    var label: String {
        switch self {
        case .inactive:
            return "Suivi arrière-plan inactif"
        case .activeAlways:
            return "Arrière-plan actif (Toujours)"
        case .foregroundOnlyWarning:
            return "Limité au premier plan (autorisation « Toujours » requise)"
        case .lowPowerAdaptive:
            return "Arrière-plan économe (batterie faible)"
        }
    }
}

/// Orchestre le fonctionnement en arrière-plan selon les autorisations iOS et le niveau de batterie.
@MainActor
final class BackgroundLocationManager: ObservableObject {
    @Published private(set) var backgroundState: BackgroundProtectionState = .inactive
    @Published var autoPowerAdaptationEnabled: Bool = true {
        didSet { evaluatePolicy() }
    }

    private let permissionManager: PermissionManager
    private let locationService: LocationService
    private let connectivityService: ConnectivityService
    private let emergencyService: EmergencyService
    private let firebaseService: FirebaseService

    private var cancellables = Set<AnyCancellable>()
    private var preferredNonSOSPrecision: LocationPrecisionMode?

    init(
        permissionManager: PermissionManager,
        locationService: LocationService,
        connectivityService: ConnectivityService,
        emergencyService: EmergencyService,
        firebaseService: FirebaseService
    ) {
        self.permissionManager = permissionManager
        self.locationService = locationService
        self.connectivityService = connectivityService
        self.emergencyService = emergencyService
        self.firebaseService = firebaseService

        bindStateChanges()
        evaluatePolicy()
    }

    func evaluatePolicy() {
        let permission = permissionManager.locationPermission
        let hasActiveSOS = emergencyService.activeEmergency != nil
        let isSharingEnabled = firebaseService.currentUserProfile?.trackingEnabled ?? false
        let shouldRunBackground = hasActiveSOS || isSharingEnabled

        guard permission.isAuthorized, shouldRunBackground else {
            locationService.setBackgroundUpdatesEnabled(false)
            locationService.setSignificantChangeMonitoringEnabled(false)
            backgroundState = .inactive
            return
        }

        if hasActiveSOS {
            if preferredNonSOSPrecision == nil {
                preferredNonSOSPrecision = locationService.precisionMode
            }
            if locationService.precisionMode != .high {
                locationService.precisionMode = .high
            }
        } else if let savedPrecision = preferredNonSOSPrecision {
            locationService.precisionMode = savedPrecision
            preferredNonSOSPrecision = nil
        }

        let isLowBattery = connectivityService.batteryLevel >= 0 && connectivityService.batteryLevel < 0.18
        let isLowPower = connectivityService.isLowPowerModeEnabled || isLowBattery

        if autoPowerAdaptationEnabled && isLowPower && !hasActiveSOS {
            if locationService.precisionMode != .batterySaver {
                locationService.precisionMode = .batterySaver
            }
            locationService.setBackgroundUpdatesEnabled(permission == .authorizedAlways)
            locationService.setSignificantChangeMonitoringEnabled(permission == .authorizedAlways)
            backgroundState = permission == .authorizedAlways ? .lowPowerAdaptive : .foregroundOnlyWarning
            return
        }

        if permission == .authorizedAlways {
            locationService.setBackgroundUpdatesEnabled(true)
            locationService.setSignificantChangeMonitoringEnabled(true)
            backgroundState = .activeAlways
        } else {
            // Permission WhenInUse : on évite de promettre un suivi permanent garanti en veille.
            locationService.setBackgroundUpdatesEnabled(hasActiveSOS)
            locationService.setSignificantChangeMonitoringEnabled(false)
            backgroundState = .foregroundOnlyWarning
        }
    }

    private func bindStateChanges() {
        permissionManager.$locationPermission
            .sink { [weak self] _ in self?.evaluatePolicy() }
            .store(in: &cancellables)

        connectivityService.$batteryLevel
            .sink { [weak self] _ in self?.evaluatePolicy() }
            .store(in: &cancellables)

        connectivityService.$isLowPowerModeEnabled
            .sink { [weak self] _ in self?.evaluatePolicy() }
            .store(in: &cancellables)

        emergencyService.$emergencies
            .sink { [weak self] _ in self?.evaluatePolicy() }
            .store(in: &cancellables)

        firebaseService.$currentUserProfile
            .sink { [weak self] _ in self?.evaluatePolicy() }
            .store(in: &cancellables)
    }
}
