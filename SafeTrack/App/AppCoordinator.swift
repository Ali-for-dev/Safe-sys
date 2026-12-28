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

/// Coordonne la navigation, l'injection des services et la résilience réseau/arrière-plan.
@MainActor
final class AppCoordinator: ObservableObject {
    @Published var selectedTab: AppTab = .dashboard
    @Published var showFallConfirmationModal: Bool = false

    let permissionManager: PermissionManager
    let locationService: LocationService
    let connectivityService: ConnectivityService
    let firebaseService: FirebaseService
    let notificationService: NotificationService
    let offlineQueue: OfflineSyncQueue
    let emergencyService: EmergencyService
    let backgroundLocationManager: BackgroundLocationManager
    let motionService: MotionService
    let emergencyDetectionManager: EmergencyDetectionManager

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
        let offlineQueue = OfflineSyncQueue()
        let emergencyService = EmergencyService(
            firebaseService: firebaseService,
            offlineQueue: offlineQueue
        )
        let backgroundLocationManager = BackgroundLocationManager(
            permissionManager: permissionManager,
            locationService: locationService,
            connectivityService: connectivityService,
            emergencyService: emergencyService,
            firebaseService: firebaseService
        )
        let motionService = MotionService()
        let emergencyDetectionManager = EmergencyDetectionManager(
            motionService: motionService,
            emergencyService: emergencyService,
            locationProvider: locationService,
            notificationService: notificationService
        )

        self.permissionManager = permissionManager
        self.locationService = locationService
        self.connectivityService = connectivityService
        self.firebaseService = firebaseService
        self.notificationService = notificationService
        self.offlineQueue = offlineQueue
        self.emergencyService = emergencyService
        self.backgroundLocationManager = backgroundLocationManager
        self.motionService = motionService
        self.emergencyDetectionManager = emergencyDetectionManager

        self.dashboardViewModel = DashboardViewModel(
            permissionManager: permissionManager,
            locationService: locationService,
            connectivityService: connectivityService,
            emergencyService: emergencyService,
            firebaseService: firebaseService,
            backgroundLocationManager: backgroundLocationManager,
            offlineQueue: offlineQueue,
            detectionManager: emergencyDetectionManager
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

    func flushPendingQueue() {
        guard firebaseService.isConfigured,
              firebaseService.isAuthenticated,
              connectivityService.connectivityStatus != .offline else {
            return
        }
        Task { [weak self] in
            guard let self else { return }
            _ = await self.offlineQueue.flush(using: self.firebaseService) { [weak self] synced in
                self?.emergencyService.markEmergencySynced(synced)
            }
        }
    }

    private func bindCloudSync() {
        locationService.$currentLocation
            .compactMap { $0 }
            .sink { [weak self] location in
                self?.syncOrQueueLocation(location)
            }
            .store(in: &cancellables)

        connectivityService.$connectivityStatus
            .removeDuplicates()
            .sink { [weak self] status in
                if status != .offline {
                    self?.flushPendingQueue()
                }
            }
            .store(in: &cancellables)

        firebaseService.$currentUserId
            .compactMap { $0 }
            .sink { [weak self] _ in
                self?.flushPendingQueue()
            }
            .store(in: &cancellables)

        notificationService.$lastOpenedEmergencyEventId
            .compactMap { $0 }
            .sink { [weak self] _ in
                self?.selectedTab = .caregiver
            }
            .store(in: &cancellables)

        emergencyDetectionManager.$state
            .sink { [weak self] detectionState in
                if case .awaitingUserConfirmation = detectionState {
                    self?.showFallConfirmationModal = true
                } else {
                    self?.showFallConfirmationModal = false
                }
            }
            .store(in: &cancellables)
    }

    private func syncOrQueueLocation(_ location: Location) {
        let hasActiveSOS = emergencyService.activeEmergency != nil
        let isSharingEnabled = firebaseService.currentUserProfile?.trackingEnabled == true
        guard hasActiveSOS || isSharingEnabled else { return }

        if let last = lastUploadedLocationTimestamp,
           location.timestamp.timeIntervalSince(last) < 10 {
            return
        }
        lastUploadedLocationTimestamp = location.timestamp

        guard firebaseService.isConfigured,
              firebaseService.isAuthenticated,
              connectivityService.connectivityStatus != .offline else {
            offlineQueue.enqueueLocation(location)
            return
        }

        let deviceSnapshot = connectivityService.snapshotDevice(
            userId: firebaseService.currentUserId ?? Constants.App.localUserId
        )
        Task { [weak self] in
            guard let self else { return }
            do {
                try await self.firebaseService.uploadLocation(location)
                try? await self.firebaseService.uploadDeviceStatus(deviceSnapshot)
            } catch {
                self.offlineQueue.enqueueLocation(location)
            }
        }
    }
}
