import Combine
import Foundation

enum AppTab: Hashable {
    case dashboard
    case map
    case sos
    case caregiver
    case history
    case settings
}

/// Coordonne la navigation et l'injection des services partagés (architecture MVVM).
@MainActor
final class AppCoordinator: ObservableObject {
    @Published var selectedTab: AppTab = .dashboard

    let permissionManager: PermissionManager
    let locationService: LocationService
    let connectivityService: ConnectivityService
    let firebaseService: FirebaseService
    let notificationService: NotificationService
    let emergencyService: EmergencyService

    let dashboardViewModel: DashboardViewModel
    let mapViewModel: MapViewModel
    let emergencyViewModel: EmergencyViewModel
    let caregiverViewModel: CaregiverViewModel

    private var cancellables = Set<AnyCancellable>()
    private var lastUploadedLocationTimestamp: Date?

    init() {
        let permissionManager = PermissionManager()
        let locationService = LocationService()
        let connectivityService = ConnectivityService()
        let firebaseService = FirebaseService()
        let notificationService = NotificationService(firebaseService: firebaseService)
        let emergencyService = EmergencyService(firebaseService: firebaseService)

        self.permissionManager = permissionManager
        self.locationService = locationService
        self.connectivityService = connectivityService
        self.firebaseService = firebaseService
        self.notificationService = notificationService
        self.emergencyService = emergencyService

        self.dashboardViewModel = DashboardViewModel(
            permissionManager: permissionManager,
            locationService: locationService,
            connectivityService: connectivityService,
            emergencyService: emergencyService,
            firebaseService: firebaseService
        )
        self.mapViewModel = MapViewModel(
            locationService: locationService,
            permissionManager: permissionManager
        )
        self.emergencyViewModel = EmergencyViewModel(
            emergencyService: emergencyService,
            locationService: locationService
        )
        self.caregiverViewModel = CaregiverViewModel(firebaseService: firebaseService)

        notificationService.configureDelegatesIfFirebaseReady()
        bindCloudSync()
    }

    private func bindCloudSync() {
        locationService.$currentLocation
            .compactMap { $0 }
            .sink { [weak self] location in
                self?.syncLocationIfAuthorized(location)
            }
            .store(in: &cancellables)

        notificationService.$lastOpenedEmergencyEventId
            .compactMap { $0 }
            .sink { [weak self] _ in
                self?.selectedTab = .caregiver
            }
            .store(in: &cancellables)
    }

    private func syncLocationIfAuthorized(_ location: Location) {
        guard firebaseService.isConfigured,
              firebaseService.isAuthenticated,
              firebaseService.currentUserProfile?.trackingEnabled == true else {
            return
        }
        if let last = lastUploadedLocationTimestamp,
           location.timestamp.timeIntervalSince(last) < 10 {
            return
        }
        lastUploadedLocationTimestamp = location.timestamp

        let deviceSnapshot = connectivityService.snapshotDevice(
            userId: firebaseService.currentUserId ?? Constants.App.localUserId
        )
        Task {
            try? await firebaseService.uploadLocation(location)
            try? await firebaseService.uploadDeviceStatus(deviceSnapshot)
        }
    }
}
