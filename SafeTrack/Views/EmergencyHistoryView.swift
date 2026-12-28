import SwiftUI

struct EmergencyHistoryView: View {
    @ObservedObject var emergencyService: EmergencyService

    var body: some View {
        NavigationStack {
            ZStack {
                SafeTrackTheme.midnightBlue.ignoresSafeArea()

                if emergencyService.emergencies.isEmpty {
                    ContentUnavailableView(
                        "Aucune alerte enregistrée",
                        systemImage: "shield.checkmark",
                        description: Text("L'historique des déclenchements SOS apparaîtra ici avec leur statut réel.")
                    )
                    .foregroundStyle(.white)
                } else {
                    List {
                        ForEach(emergencyService.emergencies) { event in
                            EmergencyRowView(event: event)
                                .listRowBackground(SafeTrackTheme.cardSurface)
                        }
                    }
                    .scrollContentBackground(.hidden)
                }
            }
            .navigationTitle("Historique")
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbar {
                if !emergencyService.emergencies.isEmpty {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Effacer", role: .destructive) {
                            emergencyService.clearHistory()
                        }
                    }
                }
            }
        }
    }
}

private struct EmergencyRowView: View {
    let event: Emergency

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(event.eventType.displayTitle)
                    .font(.headline)
                    .foregroundStyle(.white)
                Spacer()
                Text(event.createdAt.formatted(date: .abbreviated, time: .shortened))
                    .font(.caption)
                    .foregroundStyle(SafeTrackTheme.secondaryText)
            }

            HStack(spacing: 8) {
                Text(event.certainty.label)
                    .font(.caption2.weight(.semibold))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Color.white.opacity(0.12))
                    .clipShape(Capsule())

                Text(event.status.label)
                    .font(.caption2.weight(.semibold))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(statusBadgeColor.opacity(0.25))
                    .clipShape(Capsule())
            }
            .foregroundStyle(.white)

            if let lat = event.latitude, let lon = event.longitude {
                let accuracyText = event.accuracy.map { "±\(Int($0.rounded())) m" } ?? "précision inconnue"
                Text(String(format: "Position : %.5f, %.5f (%@)", lat, lon, accuracyText))
                    .font(.caption)
                    .foregroundStyle(SafeTrackTheme.secondaryText)
            } else {
                Text("Position GPS indisponible lors de l'événement")
                    .font(.caption)
                    .foregroundStyle(SafeTrackTheme.warningAmber)
            }

            if let ackBy = event.acknowledgedBy {
                Text("Accusé de réception : \(ackBy)")
                    .font(.caption)
                    .foregroundStyle(SafeTrackTheme.normalGreen)
            }
        }
        .padding(.vertical, 4)
    }

    private var statusBadgeColor: Color {
        switch event.status {
        case .acknowledged, .resolved: return SafeTrackTheme.normalGreen
        case .cancelled: return SafeTrackTheme.secondaryText
        case .pendingConfirmation, .savedLocallyOffline, .dispatchedPendingAck: return SafeTrackTheme.emergencyRed
        }
    }
}
