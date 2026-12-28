import SwiftUI

struct SettingsView: View {
    @ObservedObject var permissionManager: PermissionManager
    @ObservedObject var locationService: LocationService
    @ObservedObject var firebaseService: FirebaseService
    @ObservedObject var notificationService: NotificationService
    @ObservedObject var backgroundLocationManager: BackgroundLocationManager
    @ObservedObject var offlineQueue: OfflineSyncQueue
    let onFlushQueue: () -> Void

    @State private var experimentalFallDetectionEnabled = false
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

                Section("Détection automatique (Phase 4)") {
                    Toggle("Détection expérimentale des chutes", isOn: $experimentalFallDetectionEnabled)
                        .disabled(true)
                    Text("Disponible en Phase 4 via Core Motion. Cette détection reste expérimentale et ne garantit pas la détection de tous les malaises.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Section("Limites et confidentialité (RGPD)") {
                    Text("• Le partage de localisation est explicite et révocable à tout moment.\n• La file locale conserve les positions hors-ligne pendant 24 h maximum.\n• Si vous fermez l'application de force, iOS ne permet plus l'acquisition continue en arrière-plan.")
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
