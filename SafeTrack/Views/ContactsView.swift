import SwiftUI

struct ContactsView: View {
    @ObservedObject var firebaseService: FirebaseService
    @Environment(\.dismiss) private var dismiss

    @State private var inviteEmail = ""
    @State private var relationLabel = "Proche"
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
                            Text("Connectez-vous depuis l'écran d'accueil ou les Réglages pour ajouter des proches autorisés.")
                                .foregroundStyle(SafeTrackTheme.secondaryText)
                        }
                        .listRowBackground(SafeTrackTheme.cardSurface)
                    } else {
                        inviteSection
                        incomingInvitesSection
                        authorizedContactsSection
                    }

                    Section("Canal Discord (Phase finale)") {
                        Text("La notification vers un salon Discord sera configurée ultérieurement via Cloud Functions sécurisées, sans exposer le webhook dans l'app.")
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

    private var inviteSection: some View {
        Section("Inviter un proche autorisé") {
            TextField("E-mail du compte SafeTrack", text: $inviteEmail)
                .keyboardType(.emailAddress)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            TextField("Lien (ex. Mère, Ami, Conjoint)", text: $relationLabel)

            Button {
                sendInvite()
            } label: {
                if isSubmitting {
                    ProgressView()
                } else {
                    Label("Envoyer l'invitation", systemImage: "paperplane.fill")
                }
            }
            .disabled(isSubmitting || inviteEmail.trimmingCharacters(in: .whitespaces).isEmpty)

            if let feedbackMessage {
                Text(feedbackMessage)
                    .font(.caption)
                    .foregroundStyle(SafeTrackTheme.normalGreen)
            }
        }
        .listRowBackground(SafeTrackTheme.cardSurface)
    }

    @ViewBuilder
    private var incomingInvitesSection: some View {
        if !firebaseService.pendingIncomingInvites.isEmpty {
            Section("Invitations reçues") {
                ForEach(firebaseService.pendingIncomingInvites) { invite in
                    VStack(alignment: .leading, spacing: 8) {
                        Text("\(invite.fromDisplayName) vous invite comme « \(invite.relationLabel) »")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                        HStack {
                            Button("Accepter") {
                                respond(inviteId: invite.inviteId, accept: true)
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(SafeTrackTheme.normalGreen)

                            Button("Refuser", role: .destructive) {
                                respond(inviteId: invite.inviteId, accept: false)
                            }
                            .buttonStyle(.bordered)
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
            .listRowBackground(SafeTrackTheme.cardSurface)
        }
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

    private func sendInvite() {
        isSubmitting = true
        feedbackMessage = nil
        Task {
            do {
                try await firebaseService.inviteEmergencyContact(
                    email: inviteEmail,
                    relationLabel: relationLabel
                )
                inviteEmail = ""
                feedbackMessage = "Invitation envoyée. Le proche doit l'accepter dans son application."
            } catch {
                feedbackMessage = error.localizedDescription
            }
            isSubmitting = false
        }
    }

    private func respond(inviteId: String, accept: Bool) {
        Task {
            try? await firebaseService.respondToInvite(inviteId: inviteId, accept: accept)
        }
    }

    private func revoke(contactId: String) {
        Task {
            try? await firebaseService.revokeEmergencyContact(contactUserId: contactId)
        }
    }
}
