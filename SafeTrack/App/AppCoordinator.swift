import Combine
import Foundation

enum AppTab: Hashable {
    case dashboard
    case map
    case sos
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
    let emergencyService: EmergencyService

    let dashboardViewModel: DashboardViewModel
    let mapViewModel: MapViewModel
    let emergencyViewModel: EmergencyViewModel

    init() {
        let permissionManager = PermissionManager()
        let locationService = LocationService()
        let connectivityService = ConnectivityService()
        let emergencyService = EmergencyService()

        self.permissionManager = permissionManager
        self.locationService = locationService
        self.connectivityService = connectivityService
        self.emergencyService = emergencyService

        self.dashboardViewModel = DashboardViewModel(
            permissionManager: permissionManager,
            locationService: locationService,
            connectivityService: connectivityService,
            emergencyService: emergencyService
        )
        self.mapViewModel = MapViewModel(
            locationService: locationService,
            permissionManager: permissionManager
        )
        self.emergencyViewModel = EmergencyViewModel(
            emergencyService: emergencyService,
            locationService: locationService
        )
    }
}
