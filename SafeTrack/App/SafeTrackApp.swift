import SwiftUI
import UIKit

final class SafeTrackAppDelegate: NSObject, UIApplicationDelegate {
    weak var notificationService: NotificationService?

    func application(
        _ application: UIApplication,
        didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data
    ) {
        Task { @MainActor [weak self] in
            self?.notificationService?.handleAPNsDeviceToken(deviceToken)
        }
    }

    func application(
        _ application: UIApplication,
        didFailToRegisterForRemoteNotificationsWithError error: Error
    ) {
        AppLogger.network.error("APNs non disponible : \(error.localizedDescription, privacy: .public)")
    }
}

@main
struct SafeTrackApp: App {
    @UIApplicationDelegateAdaptor(SafeTrackAppDelegate.self) private var appDelegate
    @StateObject private var coordinator = AppCoordinator()

    var body: some Scene {
        WindowGroup {
            RootTabView(coordinator: coordinator)
                .preferredColorScheme(.dark)
                .onAppear {
                    appDelegate.notificationService = coordinator.notificationService
                }
                .fullScreenCover(isPresented: $coordinator.showFallConfirmationModal) {
                    FallConfirmationView(detectionManager: coordinator.emergencyDetectionManager)
                }
        }
    }
}

private struct RootTabView: View {
    @ObservedObject var coordinator: AppCoordinator

    var body: some View {
        TabView(selection: $coordinator.selectedTab) {
            DashboardView(
                viewModel: coordinator.dashboardViewModel,
                firebaseService: coordinator.firebaseService,
                notificationService: coordinator.notificationService,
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

            CaregiverView(
                viewModel: coordinator.caregiverViewModel,
                firebaseService: coordinator.firebaseService
            )
            .tabItem {
                Label("Proche", systemImage: "heart.text.square.fill")
            }
            .tag(AppTab.caregiver)

            EmergencyHistoryView(emergencyService: coordinator.emergencyService)
                .tabItem {
                    Label("Historique", systemImage: "clock.arrow.circlepath")
                }
                .tag(AppTab.history)

            SettingsView(
                permissionManager: coordinator.permissionManager,
                locationService: coordinator.locationService,
                firebaseService: coordinator.firebaseService,
                notificationService: coordinator.notificationService,
                backgroundLocationManager: coordinator.backgroundLocationManager,
                offlineQueue: coordinator.offlineQueue,
                detectionManager: coordinator.emergencyDetectionManager,
                motionService: coordinator.motionService,
                onFlushQueue: { coordinator.flushPendingQueue() }
            )
            .tabItem {
                Label("Réglages", systemImage: "gearshape.fill")
            }
            .tag(AppTab.settings)
        }
        .tint(SafeTrackTheme.emergencyRed)
    }
}
