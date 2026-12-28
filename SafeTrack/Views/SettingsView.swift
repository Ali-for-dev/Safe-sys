import SwiftUI

struct SettingsView: View {
    @ObservedObject var permissionManager: PermissionManager
    @ObservedObject var locationService: LocationService

    @State private var experimentalFallDetectionEnabled = false

    var body: some View {
        NavigationStack {
            Form {
                Section("Localisation & Batterie") {
                    Picker("Niveau de précision GPS", selection: $locationService.precisionMode) {
                        ForEach(LocationPrecisionMode.allCases) { mode in
                            Text(mode.title).tag(mode)
                        }
                    }

                    LabeledContent("Permission actuelle", value: permissionManager.locationPermission.label)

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

                Section("Détection automatique (Phase 4)") {
                    Toggle("Détection expérimentale des chutes", isOn: $experimentalFallDetectionEnabled)
                        .disabled(true)
                    Text("Disponible en Phase 4 via Core Motion. Cette détection reste expérimentale et ne garantit pas la détection de tous les malaises.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Section("Limites et confidentialité (RGPD)") {
                    Text("• Aucune position n'est transmise à un serveur en Phase 1.\n• Une position datant de plus de 5 minutes est explicitement signalée comme ancienne.\n• Les notifications push et alertes distantes ne garantissent jamais à 100 % la réception sans accusé de lecture.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .scrollContentBackground(.hidden)
            .background(SafeTrackTheme.midnightBlue)
            .navigationTitle("Réglages")
            .toolbarColorScheme(.dark, for: .navigationBar)
        }
    }
}
