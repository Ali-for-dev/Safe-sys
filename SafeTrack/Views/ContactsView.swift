import SwiftUI

struct ContactsView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ZStack {
                SafeTrackTheme.midnightBlue.ignoresSafeArea()

                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        infoCard(
                            title: "Contacts d'urgence (Phase 2)",
                            icon: "person.2.badge.key.fill",
                            tint: SafeTrackTheme.normalGreen,
                            description: "L'association sécurisée avec vos proches autorisés (Firebase Auth + Firestore) sera activée en Phase 2. Le partage restera explicite, consenti et révocable à tout moment."
                        )

                        infoCard(
                            title: "Notification Discord via Webhook (Fin de projet)",
                            icon: "bell.badge.fill",
                            tint: SafeTrackTheme.warningAmber,
                            description: "La notification vers un salon Discord configuré sera assurée exclusivement depuis le backend sécurisé (Cloud Functions), sans jamais stocker l'URL du webhook dans l'application iPhone."
                        )
                    }
                    .padding()
                }
            }
            .navigationTitle("Contacts d'urgence")
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Fermer") {
                        dismiss()
                    }
                }
            }
        }
    }

    private func infoCard(title: String, icon: String, tint: Color, description: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: icon)
                    .foregroundStyle(tint)
                Text(title)
                    .font(.headline)
                    .foregroundStyle(.white)
            }
            Text(description)
                .font(.subheadline)
                .foregroundStyle(SafeTrackTheme.secondaryText)
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(SafeTrackTheme.cardSurface)
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }
}
