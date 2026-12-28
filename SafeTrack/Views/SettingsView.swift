import SwiftUI

struct SettingsView: View {
    @ObservedObject var permissionManager: PermissionManager
    @ObservedObject var locationService: LocationService
    @ObservedObject var firebaseService: FirebaseService
    @ObservedObject var notificationService: NotificationService
    @ObservedObject var backgroundLocationManager: BackgroundLocationManager
    @ObservedObject var offlineQueue: OfflineSyncQueue
    @ObservedObject var detectionManager: EmergencyDetectionManager
    @ObservedObject var motionService: MotionService
    let onFlushQueue: () -> Void

    @State private var showAuthSheet = false
    @State private var showContactsSheet = false

    var body: some View {
        NavigationStack {
            Form {
                Section("Compte & Proches (Phase 2)") {
                    if !firebaseService.isConfigured {
                        Text("Firebase non configuré (GoogleService-Info.plist absent).")
                            .font(.caption)
                            .foregroundStyle(SafeTrackTheme.warningAmber)
                    } else if let profile = firebaseService.currentUserProfile {
                        LabeledContent("Nom", value: profile.displayName)
                        LabeledContent("E-mail", value: profile.email)
                        Button("Gérer mes contacts d'urgence") {
                            showContactsSheet = true
                        }
                        Button("Se déconnecter", role: .destructive) {
                            try? firebaseService.signOut()
                        }
                    } else {
                        Button("Se connecter / Créer un compte") {
                            showAuthSheet = true
                        }
                    }

                    Button("Activer les notifications push") {
                        Task {
                            await notificationService.requestAuthorizationAndRegister()
                        }
                    }
                }

                Section("Localisation, Arrière-plan & Batterie") {
                    Picker("Niveau de précision GPS", selection: $locationService.precisionMode) {
                        ForEach(LocationPrecisionMode.allCases) { mode in
                            Text(mode.title).tag(mode)
                        }
                    }

                    Toggle("Adaptation batterie automatique", isOn: $backgroundLocationManager.autoPowerAdaptationEnabled)

                    LabeledContent("Permission actuelle", value: permissionManager.locationPermission.label)
                    LabeledContent("Mode arrière-plan", value: backgroundLocationManager.backgroundState.label)

                    if permissionManager.locationPermission == .notDetermined {
                        Button("Demander l'autorisation GPS") {
                            permissionManager.requestWhenInUseLocation()
                        }
                    } else if permissionManager.locationPermission == .authorizedWhenInUse {
                        Button("Demander l'autorisation « Toujours »") {
                            permissionManager.requestAlwaysLocation()
                        }
                    } else if permissionManager.locationPermission == .denied || permissionManager.locationPermission == .restricted {
                        Button("Ouvrir les Réglages iOS") {
                            permissionManager.openAppSettings()
                        }
                    }
                }

                Section("Synchronisation hors-ligne") {
                    LabeledContent("Positions en attente", value: "\(offlineQueue.pendingLocationsCount)")
                    LabeledContent("Alertes en attente", value: "\(offlineQueue.pendingEmergenciesCount)")
                    if let lastSync = offlineQueue.lastSyncDate {
                        LabeledContent("Dernier envoi", value: lastSync.formatted(date: .omitted, time: .standard))
                    }
                    Button("Synchroniser maintenant", action: onFlushQueue)
                        .disabled(offlineQueue.isFlushing || (offlineQueue.pendingLocationsCount == 0 && offlineQueue.pendingEmergenciesCount == 0))
                }

                Section("Détection automatique expérimentale (Phase 4)") {
                    Toggle("Activer la détection de chute", isOn: $detectionManager.config.isEnabled)

                    LabeledContent("Capteurs", value: motionService.sensorDescription)
                    LabeledContent("État", value: detectionManager.state.label)

                    Picker("Sensibilité à l'impact", selection: $detectionManager.config.impactThresholdG) {
                        Text("Élevée (2.2 G)").tag(2.2)
                        Text("Standard (2.6 G)").tag(2.6)
                        Text("Modérée (3.2 G)").tag(3.2)
                    }

                    Picker("Délai de confirmation", selection: $detectionManager.config.confirmationTimeoutSeconds) {
                        Text("10 secondes").tag(10)
                        Text("20 secondes").tag(20)
                        Text("30 secondes").tag(30)
                    }

                    Text("Avertissement : cette détection analyse les impacts suivis d'un changement d'orientation et d'une immobilité. Elle est expérimentale, ne garantit pas la détection d'un malaise et n'utilise jamais l'immobilité seule comme déclencheur.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Section("Limites et confidentialité (RGPD)") {
                    Text("• Le partage de localisation est explicite et révocable à tout moment.\n• La file locale conserve les positions hors-ligne pendant 24 h maximum.\n• Si vous fermez l'application de force, iOS ne permet plus l'acquisition continue ni l'analyse Core Motion en arrière-plan.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .scrollContentBackground(.hidden)
            .background(SafeTrackTheme.midnightBlue)
            .navigationTitle("Réglages")
            .toolbarColorScheme(.dark, for: .navigationBar)
            .sheet(isPresented: $showAuthSheet) {
                AuthView(firebaseService: firebaseService, notificationService: notificationService)
            }
            .sheet(isPresented: $showContactsSheet) {
                ContactsView(firebaseService: firebaseService)
            }
        }
    }
}
