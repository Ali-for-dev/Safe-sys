import MapKit
import SwiftUI

struct CaregiverView: View {
    @ObservedObject var viewModel: CaregiverViewModel
    @ObservedObject var firebaseService: FirebaseService

    var body: some View {
        NavigationStack {
            ZStack {
                SafeTrackTheme.midnightBlue.ignoresSafeArea()

                if !firebaseService.isConfigured || !firebaseService.isAuthenticated {
                    ContentUnavailableView(
                        "Espace Proche indisponible",
                        systemImage: "person.badge.shield.checkmark",
                        description: Text("Configurez Firebase et connectez-vous pour suivre un proche autorisé et accuser réception des alertes.")
                    )
                    .foregroundStyle(.white)
                } else if viewModel.monitoredProfiles.isEmpty {
                    ContentUnavailableView(
                        "Aucun proche suivi",
                        systemImage: "person.2.slash",
                        description: Text("Lorsqu'un proche vous aura invité et que vous aurez accepté dans Contacts, sa position et ses alertes apparaîtront ici.")
                    )
                    .foregroundStyle(.white)
                } else {
                    ScrollView {
                        VStack(spacing: 16) {
                            personPickerCard
                            if let emergency = viewModel.latestOpenEmergency {
                                activeEmergencyBanner(emergency)
                            }
                            monitoredMapCard
                            statusDetailsCard
                        }
                        .padding()
                    }
                }
            }
            .navigationTitle("Vue Proche")
            .toolbarColorScheme(.dark, for: .navigationBar)
        }
    }

    private var personPickerCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Personne protégée")
                .font(.caption.weight(.semibold))
                .foregroundStyle(SafeTrackTheme.secondaryText)

            Picker(
                "Personne suivie",
                selection: Binding(
                    get: { viewModel.selectedUserId ?? "" },
                    set: { viewModel.selectedUserId = $0 }
                )
            ) {
                ForEach(viewModel.monitoredProfiles) { person in
                    Text(person.displayName).tag(person.userId)
                }
            }
            .pickerStyle(.menu)
            .tint(.white)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(SafeTrackTheme.cardSurface)
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }

    private func activeEmergencyBanner(_ emergency: Emergency) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.white)
                Text(emergency.eventType.displayTitle)
                    .font(.headline.bold())
                    .foregroundStyle(.white)
                Spacer()
                Text(emergency.certainty.label)
                    .font(.caption2.weight(.semibold))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color.black.opacity(0.25))
                    .clipShape(Capsule())
                    .foregroundStyle(.white)
            }

            Text("Déclenchée à \(emergency.createdAt.formatted(date: .omitted, time: .standard)) • \(emergency.status.label)")
                .font(.subheadline)
                .foregroundStyle(.white.opacity(0.92))

            Button {
                viewModel.acknowledgeEmergency(emergency)
            } label: {
                HStack {
                    Spacer()
                    if viewModel.isAcknowledging {
                        ProgressView().tint(.white)
                    } else {
                        Label("Confirmer la réception de l'alerte", systemImage: "checkmark.shield.fill")
                            .font(.subheadline.bold())
                    }
                    Spacer()
                }
                .padding(.vertical, 14)
                .background(SafeTrackTheme.normalGreen)
                .foregroundStyle(.white)
                .clipShape(RoundedRectangle(cornerRadius: 12))
            }
            .disabled(viewModel.isAcknowledging)

            if let actionMessage = viewModel.actionMessage {
                Text(actionMessage)
                    .font(.caption)
                    .foregroundStyle(.white)
            }
        }
        .padding()
        .background(
            LinearGradient(
                colors: [SafeTrackTheme.emergencyRed, SafeTrackTheme.emergencyRedDark],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        )
        .clipShape(RoundedRectangle(cornerRadius: 18))
    }

    private var monitoredMapCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Map(position: $viewModel.cameraPosition) {
                if let loc = viewModel.latestLocation, loc.isValidCoordinate {
                    Marker(viewModel.selectedProfile?.displayName ?? "Position", coordinate: loc.coordinate)
                        .tint(SafeTrackTheme.emergencyRed)
                    MapCircle(center: loc.coordinate, radius: max(loc.accuracy, 5))
                        .foregroundStyle(SafeTrackTheme.normalGreen.opacity(0.18))
                        .stroke(SafeTrackTheme.normalGreen.opacity(0.65), lineWidth: 1.5)
                }
            }
            .frame(height: 260)
            .clipShape(RoundedRectangle(cornerRadius: 14))

            if let loc = viewModel.latestLocation {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    HStack {
                        Text(loc.freshness(relativeTo: context.date).label)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(loc.freshness(relativeTo: context.date) == .stale ? SafeTrackTheme.emergencyRed : SafeTrackTheme.normalGreen)
                        Spacer()
                        Text("Il y a \(Int(loc.ageSeconds(relativeTo: context.date))) s • ±\(Int(loc.accuracy.rounded())) m")
                            .font(.caption)
                            .foregroundStyle(SafeTrackTheme.secondaryText)
                    }
                }

                Button {
                    viewModel.openDirectionsInAppleMaps()
                } label: {
                    Label("Itinéraire vers la dernière position", systemImage: "arrow.triangle.turn.up.right.diamond.fill")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(SafeTrackTheme.deepSlate)
                        .foregroundStyle(.white)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                }
            } else {
                Text("Aucune position partagée disponible pour cette personne.")
                    .font(.subheadline)
                    .foregroundStyle(SafeTrackTheme.secondaryText)
            }
        }
        .padding()
        .background(SafeTrackTheme.cardSurface)
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }

    private var statusDetailsCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("État du téléphone suivi")
                .font(.headline)
                .foregroundStyle(.white)

            if let device = viewModel.latestDevice {
                LabeledContent("Connectivité", value: device.connectivityStatus.label)
                LabeledContent("Batterie", value: device.batteryPercentageText)
                LabeledContent("Dernier signal", value: device.lastUpdate.formatted(date: .abbreviated, time: .standard))
            } else {
                Text("Aucune télémétrie appareil reçue.")
                    .font(.subheadline)
                    .foregroundStyle(SafeTrackTheme.secondaryText)
            }
        }
        .font(.subheadline)
        .foregroundStyle(SafeTrackTheme.secondaryText)
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(SafeTrackTheme.cardSurface)
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }
}
