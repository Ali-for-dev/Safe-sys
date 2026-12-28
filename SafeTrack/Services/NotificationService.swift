import FirebaseMessaging
import Foundation
import UIKit
import UserNotifications

/// Gère les permissions de notification push, le jeton FCM/APNs et la réception au premier plan.
@MainActor
final class NotificationService: NSObject, ObservableObject {
    @Published private(set) var authorizationStatus: UNAuthorizationStatus = .notDetermined
    @Published private(set) var latestFCMToken: String?
    @Published private(set) var lastOpenedEmergencyEventId: String?

    private weak var firebaseService: FirebaseService?

    init(firebaseService: FirebaseService? = nil) {
        self.firebaseService = firebaseService
        super.init()
    }

    func attach(firebaseService: FirebaseService) {
        self.firebaseService = firebaseService
    }

    func configureDelegatesIfFirebaseReady() {
        UNUserNotificationCenter.current().delegate = self
        if firebaseService?.isConfigured == true {
            Messaging.messaging().delegate = self
        }
        Task {
            await refreshAuthorizationStatus()
        }
    }

    func requestAuthorizationAndRegister() async {
        do {
            let granted = try await UNUserNotificationCenter.current().requestAuthorization(
                options: [.alert, .sound, .badge]
            )
            await refreshAuthorizationStatus()
            if granted {
                UIApplication.shared.registerForRemoteNotifications()
            }
        } catch {
            AppLogger.network.error("Erreur autorisation notifications : \(error.localizedDescription, privacy: .public)")
        }
    }

    func handleAPNsDeviceToken(_ deviceToken: Data) {
        guard firebaseService?.isConfigured == true else { return }
        Messaging.messaging().apnsToken = deviceToken
    }

    func refreshAuthorizationStatus() async {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        authorizationStatus = settings.authorizationStatus
    }

    func presentLocalFallPrompt(timeoutSeconds: Int) async {
        let content = UNMutableNotificationContent()
        content.title = "SafeTrack — Chute potentielle détectée"
        content.body = "Confirmez que tout va bien sous \(timeoutSeconds) s, sinon une alerte sera créée."
        content.sound = .default

        let request = UNNotificationRequest(
            identifier: "safetrack.fall.confirmation",
            content: content,
            trigger: nil
        )
        try? await UNUserNotificationCenter.current().add(request)
    }

    private func handleUpdatedToken(_ token: String?) {
        guard let token, !token.isEmpty else { return }
        latestFCMToken = token
        Task {
            await firebaseService?.saveFCMToken(token)
        }
    }
}

extension NotificationService: UNUserNotificationCenterDelegate {
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .sound, .badge]
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse
    ) async {
        let eventId = response.notification.request.content.userInfo["eventId"] as? String
        Task { @MainActor [weak self] in
            self?.lastOpenedEmergencyEventId = eventId
        }
    }
}

extension NotificationService: MessagingDelegate {
    nonisolated func messaging(_ messaging: Messaging, didReceiveRegistrationToken fcmToken: String?) {
        Task { @MainActor [weak self] in
            self?.handleUpdatedToken(fcmToken)
        }
    }
}
