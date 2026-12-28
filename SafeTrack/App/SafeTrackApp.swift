import SwiftUI

@main
struct SafeTrackApp: App {
    @StateObject private var coordinator = AppCoordinator()

    var body: some Scene {
        WindowGroup {
            RootTabView(coordinator: coordinator)
                .preferredColorScheme(.dark)
        }
    }
}

private struct RootTabView: View {
    @ObservedObject var coordinator: AppCoordinator

    var body: some View {
        TabView(selection: $coordinator.selectedTab) {
            DashboardView(
                viewModel: coordinator.dashboardViewModel,
                onOpenSOS: { coordinator.selectedTab = .sos },
                onOpenMap: { coordinator.selectedTab = .map }
            )
            .tabItem {
                Label("Accueil", systemImage: "shield.lefthalf.filled")
            }
            .tag(AppTab.dashboard)

            MapView(viewModel: coordinator.mapViewModel)
                .tabItem {
                    Label("Carte", systemImage: "map.fill")
                }
                .tag(AppTab.map)

            SOSView(viewModel: coordinator.emergencyViewModel)
                .tabItem {
                    Label("SOS", systemImage: "sos.circle.fill")
                }
                .tag(AppTab.sos)

            EmergencyHistoryView(emergencyService: coordinator.emergencyService)
                .tabItem {
                    Label("Historique", systemImage: "clock.arrow.circlepath")
                }
                .tag(AppTab.history)

            SettingsView(
                permissionManager: coordinator.permissionManager,
                locationService: coordinator.locationService
            )
            .tabItem {
                Label("Réglages", systemImage: "gearshape.fill")
            }
            .tag(AppTab.settings)
        }
        .tint(SafeTrackTheme.emergencyRed)
    }
}
