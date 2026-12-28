import SwiftUI

struct AuthView: View {
    @ObservedObject var firebaseService: FirebaseService
    @ObservedObject var notificationService: NotificationService
    @Environment(\.dismiss) private var dismiss

    @State private var isSignUpMode = false
    @State private var displayName = ""
    @State private var email = ""
    @State private var password = ""
    @State private var isLoading = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            Form {
                if !firebaseService.isConfigured {
                    Section {
                        Text("Firebase n'est pas configuré dans ce build (GoogleService-Info.plist manquant).")
                            .foregroundStyle(SafeTrackTheme.warningAmber)
                    }
                }

                Section(isSignUpMode ? "Créer un compte SafeTrack" : "Connexion") {
                    if isSignUpMode {
                        TextField("Nom affiché aux proches", text: $displayName)
                            .textContentType(.name)
                    }
                    TextField("Adresse e-mail", text: $email)
                        .keyboardType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .textContentType(.emailAddress)

                    SecureField("Mot de passe (8 caractères min.)", text: $password)
                        .textContentType(isSignUpMode ? .newPassword : .password)
                }

                if let errorMessage {
                    Section {
                        Text(errorMessage)
                            .font(.footnote)
                            .foregroundStyle(SafeTrackTheme.emergencyRed)
                    }
                }

                Section {
                    Button {
                        submit()
                    } label: {
                        HStack {
                            Spacer()
                            if isLoading {
                                ProgressView()
                            } else {
                                Text(isSignUpMode ? "Créer mon compte" : "Se connecter")
                                    .fontWeight(.semibold)
                            }
                            Spacer()
                        }
                    }
                    .disabled(isLoading || !firebaseService.isConfigured)

                    Button(isSignUpMode ? "J'ai déjà un compte" : "Créer un nouveau compte") {
                        isSignUpMode.toggle()
                        errorMessage = nil
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(SafeTrackTheme.midnightBlue)
            .navigationTitle("Compte SafeTrack")
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Fermer") { dismiss() }
                }
            }
        }
    }

    private func submit() {
        isLoading = true
        errorMessage = nil
        Task {
            do {
                if isSignUpMode {
                    try await firebaseService.signUp(
                        email: email,
                        password: password,
                        displayName: displayName
                    )
                } else {
                    try await firebaseService.signIn(email: email, password: password)
                }
                await notificationService.requestAuthorizationAndRegister()
                dismiss()
            } catch {
                errorMessage = error.localizedDescription
            }
            isLoading = false
        }
    }
}
