import SwiftUI
import UIKit

struct ContactsView: View {
    @ObservedObject var firebaseService: FirebaseService
    @Environment(\.dismiss) private var dismiss

    @State private var relationLabel = "Proche"
    @State private var generatedCode: String?
    @State private var codeToRedeem = ""
    @State private var isSubmitting = false
    @State private var feedbackMessage: String?

    var body: some View {
        NavigationStack {
            ZStack {
                SafeTrackTheme.midnightBlue.ignoresSafeArea()

                List {
                    if !firebaseService.isConfigured {
                        Section {
                            Text("Firebase n'est pas configuré dans ce build. Ajoutez GoogleService-Info.plist pour gérer vos proches.")
                                .foregroundStyle(SafeTrackTheme.warningAmber)
                        }
                        .listRowBackground(SafeTrackTheme.cardSurface)
                    } else if !firebaseService.isAuthenticated {
                        Section {
                            Text("Connectez-vous depuis l'écran d'accueil ou les Réglages pour associer un proche.")
                                .foregroundStyle(SafeTrackTheme.secondaryText)
                        }
                        .listRowBackground(SafeTrackTheme.cardSurface)
                    } else {
                        createInviteCodeSection
                        redeemInviteCodeSection
                        authorizedContactsSection
                    }

                    Section("Canal Discord (Phase finale)") {
                        Text("La notification vers un salon Discord sera configurée en phase finale via un relais serveur sécurisé, sans jamais stocker le webhook dans l'application.")
                            .font(.caption)
                            .foregroundStyle(SafeTrackTheme.secondaryText)
                    }
                    .listRowBackground(SafeTrackTheme.cardSurface)
                }
                .scrollContentBackground(.hidden)
            }
            .navigationTitle("Contacts d'urgence")
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Fermer") { dismiss() }
                }
            }
        }
    }

    private var createInviteCodeSection: some View {
        Section("Autoriser un proche (Code d'invitation)") {
            TextField("Lien (ex. Mère, Ami, Conjoint)", text: $relationLabel)

            Button {
                generateCode()
            } label: {
                if isSubmitting {
                    ProgressView()
                } else {
                    Label("Générer un code à partager", systemImage: "qrcode")
                }
            }
            .disabled(isSubmitting)

            if let generatedCode {
                HStack {
                    Text(generatedCode)
                        .font(.system(.title3, design: .monospaced).bold())
                        .foregroundStyle(SafeTrackTheme.normalGreen)
                    Spacer()
                    Button("Copier") {
                        UIPasteboard.general.string = generatedCode
                        feedbackMessage = "Code copié dans le presse-papiers."
                    }
                    .buttonStyle(.bordered)
                }
            }

            let pendingCodes = firebaseService.outgoingInvites.filter { $0.status == "pending" }
            if !pendingCodes.isEmpty {
                ForEach(pendingCodes) { invite in
                    HStack {
                        Text(invite.inviteId)
                            .font(.system(.subheadline, design: .monospaced))
                            .foregroundStyle(.white)
                        Spacer()
                        Text("\(invite.relationLabel) • En attente")
                            .font(.caption)
                            .foregroundStyle(SafeTrackTheme.secondaryText)
                    }
                }
            }
        }
        .listRowBackground(SafeTrackTheme.cardSurface)
    }

    private var redeemInviteCodeSection: some View {
        Section("Rejoindre comme proche aidant") {
            TextField("Code reçu (ex. ST-AB12CD)", text: $codeToRedeem)
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()

            Button {
                redeemCode()
            } label: {
                Label("Valider le code", systemImage: "checkmark.circle.fill")
            }
            .disabled(isSubmitting || codeToRedeem.trimmingCharacters(in: .whitespaces).isEmpty)

            if let feedbackMessage {
                Text(feedbackMessage)
                    .font(.caption)
                    .foregroundStyle(SafeTrackTheme.normalGreen)
            }
        }
        .listRowBackground(SafeTrackTheme.cardSurface)
    }

    private var authorizedContactsSection: some View {
        Section("Proches ayant accès à mes alertes") {
            let contacts = firebaseService.currentUserProfile?.emergencyContacts ?? []
            if contacts.isEmpty {
                Text("Aucun proche autorisé pour le moment.")
                    .foregroundStyle(SafeTrackTheme.secondaryText)
            } else {
                ForEach(contacts) { contact in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(contact.displayName)
                                .font(.headline)
                                .foregroundStyle(.white)
                            Text(contact.relationLabel)
                                .font(.caption)
                                .foregroundStyle(SafeTrackTheme.secondaryText)
                        }
                        Spacer()
                        Button("Révoquer", role: .destructive) {
                            revoke(contactId: contact.contactId)
                        }
                        .font(.caption.weight(.semibold))
                    }
                }
            }
        }
        .listRowBackground(SafeTrackTheme.cardSurface)
    }

    private func generateCode() {
        isSubmitting = true
        feedbackMessage = nil
        Task {
            do {
                let code = try await firebaseService.createInviteCode(relationLabel: relationLabel)
                generatedCode = code
                feedbackMessage = "Partagez le code \(code) à votre proche."
            } catch {
                feedbackMessage = error.localizedDescription
            }
            isSubmitting = false
        }
    }

    private func redeemCode() {
        isSubmitting = true
        feedbackMessage = nil
        Task {
            do {
                try await firebaseService.redeemInviteCode(codeToRedeem)
                codeToRedeem = ""
                feedbackMessage = "Code validé ! Dès que votre proche ouvre son app, sa fiche apparaîtra dans Vue Proche."
            } catch {
                feedbackMessage = error.localizedDescription
            }
            isSubmitting = false
        }
    }

    private func revoke(contactId: String) {
        Task {
            try? await firebaseService.revokeEmergencyContact(contactUserId: contactId)
        }
    }
}
