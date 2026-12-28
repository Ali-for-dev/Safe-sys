import SwiftUI

struct DashboardView: View {
    @ObservedObject var viewModel: DashboardViewModel
    @ObservedObject var firebaseService: FirebaseService
    @ObservedObject var notificationService: NotificationService
    let onOpenSOS: () -> Void
    let onOpenMap: () -> Void

    @State private var showContacts = false
    @State private var showAuthSheet = false

    var body: some View {
        NavigationStack {
            ZStack {
                SafeTrackTheme.midnightBlue.ignoresSafeArea()

                ScrollView {
                    VStack(spacing: 18) {
                        statusHeaderCard
                        sosQuickActionCard
                        cloudSharingCard
                        telemetryGrid
                        locationFreshnessCard
                        quickLinksSection
                    }
                    .padding()
                }
            }
            .navigationTitle("SafeTrack")
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showContacts = true
                    } label: {
                        Image(systemName: "person.2.fill")
                            .foregroundStyle(.white)
                    }
                    .accessibilityLabel("Contacts d'urgence")
                }
            }
            .sheet(isPresented: $showContacts) {
                ContactsView(firebaseService: firebaseService)
            }
            .sheet(isPresented: $showAuthSheet) {
                AuthView(firebaseService: firebaseService, notificationService: notificationService)
            }
        }
    }

    private var statusHeaderCard: some View {
        let state = viewModel.operationalState
        let accentColor = statusColor(for: state)

        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Circle()
                    .fill(accentColor)
                    .frame(width: 14, height: 14)
                Text(state.title)
                    .font(.headline)
                    .foregroundStyle(SafeTrackTheme.primaryText)
                Spacer()
                Text(viewModel.locationPermission.label)
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(accentColor.opacity(0.22))
                    .foregroundStyle(.white)
                    .clipShape(Capsule())
            }

            Text(state.detail)
                .font(.subheadline)
                .foregroundStyle(SafeTrackTheme.secondaryText)

            if !viewModel.locationPermission.isAuthorized {
                Button {
                    viewModel.requestLocationAndStart()
                } label: {
                    Label(
                        viewModel.locationPermission == .notDetermined
                            ? "Autoriser la localisation GPS"
                            : "Ouvrir les Réglages iOS",
                        systemImage: "location.fill"
                    )
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(SafeTrackTheme.normalGreen)
                    .foregroundStyle(.white)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                }
            }
            if viewModel.locationPermission == .authorizedWhenInUse && viewModel.isTrackingEnabled {
                Button {
                    viewModel.permissionManager.requestAlwaysLocation()
                } label: {
                    Label("Activer le suivi « Toujours » (arrière-plan)", systemImage: "location.circle")
                        .font(.caption.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(SafeTrackTheme.warningAmber.opacity(0.85))
                        .foregroundStyle(.white)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                }
            }

            HStack {
                Text(viewModel.backgroundState.label)
                    .font(.caption2)
                    .foregroundStyle(SafeTrackTheme.secondaryText)
                Spacer()
                if viewModel.pendingSyncCount > 0 {
                    Text("\(viewModel.pendingSyncCount) en file locale")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(SafeTrackTheme.warningAmber)
                }
            }

            Text("Chutes (Core Motion) : \(viewModel.fallDetectionState.label)")
                .font(.caption2)
                .foregroundStyle(SafeTrackTheme.secondaryText)
        }
        .padding()
        .background(SafeTrackTheme.cardSurface)
        .overlay(
            RoundedRectangle(cornerRadius: 16)
                .stroke(accentColor.opacity(0.55), lineWidth: 1.5)
        )
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }

    private var sosQuickActionCard: some View {
        Button(action: onOpenSOS) {
            HStack(spacing: 16) {
                Image(systemName: "sos.circle.fill")
                    .font(.system(size: 44))
                    .foregroundStyle(.white)

                VStack(alignment: .leading, spacing: 4) {
                    Text("Déclencher un SOS")
                        .font(.title3.bold())
                        .foregroundStyle(.white)
                    Text("Appui prolongé sécurisé avec délai d'annulation")
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.88))
                }

                Spacer()

                Image(systemName: "chevron.right")
                    .font(.headline)
                    .foregroundStyle(.white.opacity(0.8))
            }
            .padding(18)
            .background(
                LinearGradient(
                    colors: [SafeTrackTheme.emergencyRed, SafeTrackTheme.emergencyRedDark],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
            .clipShape(RoundedRectangle(cornerRadius: 18))
        }
        .accessibilityLabel("Accéder à l'écran d'alerte SOS")
    }

    private var cloudSharingCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !firebaseService.isConfigured {
                HStack {
                    Image(systemName: "icloud.slash")
                        .foregroundStyle(SafeTrackTheme.warningAmber)
                    Text("Backend Firebase non configuré sur ce build")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                }
                Text("Ajoutez GoogleService-Info.plist au projet Xcode pour activer les comptes, les proches et les notifications push.")
                    .font(.caption)
                    .foregroundStyle(SafeTrackTheme.secondaryText)
            } else if !firebaseService.isAuthenticated {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Compte SafeTrack requis pour le partage")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                        Text("Connectez-vous pour autoriser vos proches.")
                            .font(.caption)
                            .foregroundStyle(SafeTrackTheme.secondaryText)
                    }
                    Spacer()
                    Button("Connexion") {
                        showAuthSheet = true
                    }
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(SafeTrackTheme.normalGreen)
                    .foregroundStyle(.white)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                }
            } else {
                Toggle(isOn: Binding(
                    get: { viewModel.isTrackingEnabled },
                    set: { viewModel.toggleTrackingSharing($0) }
                )) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Partager ma position avec mes proches")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                        Text(viewModel.isTrackingEnabled
                             ? "Actif — révocable à tout moment"
                             : "Désactivé — vos proches ne voient pas votre position")
                            .font(.caption)
                            .foregroundStyle(SafeTrackTheme.secondaryText)
                    }
                }
                .tint(SafeTrackTheme.normalGreen)
            }
        }
        .padding()
        .background(SafeTrackTheme.cardSurface)
        .overlay(
            RoundedRectangle(cornerRadius: 16)
                .stroke(SafeTrackTheme.subtleBorder, lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }

    private var telemetryGrid: some View {
        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
            TelemetryTile(
                title: "GPS",
                value: viewModel.isGPSUpdating ? "Actif" : "En pause",
                subtitle: accuracySubtitle,
                icon: "location.circle.fill",
                tint: viewModel.currentLocation != nil ? SafeTrackTheme.normalGreen : SafeTrackTheme.warningAmber
            )

            TelemetryTile(
                title: "Réseau",
                value: viewModel.connectivityStatus.label,
                subtitle: viewModel.networkInterface,
                icon: viewModel.connectivityStatus == .offline ? "wifi.slash" : "wifi",
                tint: viewModel.connectivityStatus == .online ? SafeTrackTheme.normalGreen : SafeTrackTheme.emergencyRed
            )

            TelemetryTile(
                title: "Batterie",
                value: viewModel.batteryText,
                subtitle: viewModel.isLowPowerMode ? "Mode économie actif" : "Surveillance active",
                icon: "battery.75percent",
                tint: viewModel.batteryLevel >= 0 && viewModel.batteryLevel < 0.2
                    ? SafeTrackTheme.emergencyRed
                    : SafeTrackTheme.normalGreen
            )

            TelemetryTile(
                title: "Suivi GPS",
                value: viewModel.isGPSUpdating ? "Désactiver" : "Activer",
                subtitle: viewModel.locationService.precisionMode.title,
                icon: viewModel.isGPSUpdating ? "pause.circle.fill" : "play.circle.fill",
                tint: SafeTrackTheme.secondaryText
            )
            .onTapGesture {
                viewModel.toggleGPS()
            }
        }
    }

    private var locationFreshnessCard: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let location = viewModel.currentLocation
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Dernière position acquise")
                        .font(.headline)
                        .foregroundStyle(SafeTrackTheme.primaryText)
                    Spacer()
                    if let location {
                        Text(location.freshness(relativeTo: context.date).label)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(freshnessColor(location.freshness(relativeTo: context.date)))
                    }
                }

                if let location {
                    Text(
                        String(
                            format: "Lat: %.5f  •  Lon: %.5f",
                            location.latitude,
                            location.longitude
                        )
                    )
                    .font(.system(.subheadline, design: .monospaced))
                    .foregroundStyle(SafeTrackTheme.primaryText)

                    HStack {
                        Text("Actualisée il y a \(Int(location.ageSeconds(relativeTo: context.date))) s")
                        Spacer()
                        Text("Précision : ±\(Int(location.accuracy.rounded())) m")
                    }
                    .font(.caption)
                    .foregroundStyle(SafeTrackTheme.secondaryText)
                } else {
                    Text(viewModel.locationError ?? "Aucune position GPS enregistrée pour le moment.")
                        .font(.subheadline)
                        .foregroundStyle(SafeTrackTheme.secondaryText)
                }
            }
            .padding()
            .background(SafeTrackTheme.cardSurface)
            .overlay(
                RoundedRectangle(cornerRadius: 16)
                    .stroke(SafeTrackTheme.subtleBorder, lineWidth: 1)
            )
            .clipShape(RoundedRectangle(cornerRadius: 16))
        }
    }

    private var quickLinksSection: some View {
        HStack(spacing: 12) {
            Button(action: onOpenMap) {
                Label("Ouvrir la carte", systemImage: "map.fill")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .background(SafeTrackTheme.deepSlate)
                    .foregroundStyle(.white)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
            }

            Button {
                showContacts = true
            } label: {
                Label("Contacts", systemImage: "person.crop.circle.badge.checkmark")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .background(SafeTrackTheme.deepSlate)
                    .foregroundStyle(.white)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
            }
        }
    }

    private var accuracySubtitle: String {
        guard let location = viewModel.currentLocation else { return "En attente de signal" }
        return "±\(Int(location.accuracy.rounded())) m (\(location.accuracyQuality.label))"
    }

    private func statusColor(for state: SystemOperationalState) -> Color {
        switch state {
        case .activeSOS: return SafeTrackTheme.emergencyRed
        case .cloudProtected, .localOnlyPhase1: return SafeTrackTheme.normalGreen
        case .gpsUnavailable, .offline: return SafeTrackTheme.warningAmber
        }
    }

    private func freshnessColor(_ freshness: LocationFreshness) -> Color {
        switch freshness {
        case .live: return SafeTrackTheme.normalGreen
        case .recent: return SafeTrackTheme.warningAmber
        case .stale: return SafeTrackTheme.emergencyRed
        }
    }
}

private struct TelemetryTile: View {
    let title: String
    let value: String
    let subtitle: String
    let icon: String
    let tint: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: icon)
                    .foregroundStyle(tint)
                Text(title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(SafeTrackTheme.secondaryText)
            }
            Text(value)
                .font(.headline)
                .foregroundStyle(SafeTrackTheme.primaryText)
                .lineLimit(1)
            Text(subtitle)
                .font(.caption2)
                .foregroundStyle(SafeTrackTheme.secondaryText)
                .lineLimit(2)
        }
        .frame(maxWidth: .infinity, minHeight: 92, alignment: .topLeading)
        .padding(14)
        .background(SafeTrackTheme.cardSurface)
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .stroke(SafeTrackTheme.subtleBorder, lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }
}
