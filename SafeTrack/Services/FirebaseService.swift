import FirebaseAuth
import FirebaseCore
import FirebaseFirestore
import FirebaseFunctions
import Foundation

enum FirebaseConfigurationState: Equatable {
    case unconfigured
    case configured
}

enum FirebaseServiceError: LocalizedError {
    case notConfigured
    case notAuthenticated
    case invalidInput(String)

    var errorDescription: String? {
        switch self {
        case .notConfigured:
            return "Firebase n'est pas encore configuré (fichier GoogleService-Info.plist absent)."
        case .notAuthenticated:
            return "Vous devez être connecté pour effectuer cette action."
        case .invalidInput(let message):
            return message
        }
    }
}

private final class ListenerBag: @unchecked Sendable {
    var registrations: [ListenerRegistration] = []

    func add(_ registration: ListenerRegistration) {
        registrations.append(registration)
    }

    func removeAll() {
        for reg in registrations {
            reg.remove()
        }
        registrations.removeAll()
    }

    deinit {
        removeAll()
    }
}

/// Service central d'authentification, synchronisation Firestore et appels sécurisés Cloud Functions.
@MainActor
final class FirebaseService: ObservableObject {
    @Published private(set) var configurationState: FirebaseConfigurationState = .unconfigured
    @Published private(set) var currentUserId: String?
    @Published private(set) var currentUserProfile: User?
    @Published private(set) var pendingIncomingInvites: [ContactInvite] = []
    @Published private(set) var monitoredProfiles: [User] = []
    @Published private(set) var lastErrorMessage: String?

    var isConfigured: Bool { configurationState == .configured }
    var isAuthenticated: Bool { currentUserId != nil }

    private let listenerBag = ListenerBag()
    private let monitoredListenerBag = ListenerBag()

    init(autoConfigure: Bool = true) {
        if autoConfigure {
            configureIfAvailable()
        }
    }

    func configureIfAvailable() {
        guard Bundle.main.path(forResource: "GoogleService-Info", ofType: "plist") != nil else {
            configurationState = .unconfigured
            AppLogger.security.info("GoogleService-Info.plist absent : démarrage en mode local.")
            return
        }

        if FirebaseApp.app() == nil {
            FirebaseApp.configure()
        }
        configurationState = .configured
        observeAuthChanges()
    }

    // MARK: - Authentification

    func signUp(email: String, password: String, displayName: String) async throws {
        guard isConfigured else { throw FirebaseServiceError.notConfigured }
        guard Validators.isValidEmail(email) else {
            throw FirebaseServiceError.invalidInput("Adresse e-mail invalide.")
        }
        guard Validators.isValidDisplayName(displayName) else {
            throw FirebaseServiceError.invalidInput("Nom d'affichage invalide (2 à 60 caractères).")
        }
        guard password.count >= 8 else {
            throw FirebaseServiceError.invalidInput("Le mot de passe doit contenir au moins 8 caractères.")
        }

        let normalizedEmail = email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let trimmedName = displayName.trimmingCharacters(in: .whitespacesAndNewlines)

        let result = try await Auth.auth().createUser(withEmail: normalizedEmail, password: password)
        let changeRequest = result.user.createProfileChangeRequest()
        changeRequest.displayName = trimmedName
        try await changeRequest.commitChanges()

        let newUser = User(
            userId: result.user.uid,
            displayName: trimmedName,
            email: normalizedEmail,
            emergencyContacts: [],
            emergencyContactIds: [],
            monitoredUserIds: [],
            trackingEnabled: false,
            createdAt: Date()
        )
        try Firestore.firestore()
            .collection("users")
            .document(result.user.uid)
            .setData(from: newUser)

        currentUserId = result.user.uid
        currentUserProfile = newUser
        startUserListeners(uid: result.user.uid)
    }

    func signIn(email: String, password: String) async throws {
        guard isConfigured else { throw FirebaseServiceError.notConfigured }
        let normalizedEmail = email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let result = try await Auth.auth().signIn(withEmail: normalizedEmail, password: password)
        currentUserId = result.user.uid
        startUserListeners(uid: result.user.uid)
    }

    func signOut() throws {
        guard isConfigured else { return }
        try Auth.auth().signOut()
        listenerBag.removeAll()
        monitoredListenerBag.removeAll()
        currentUserId = nil
        currentUserProfile = nil
        pendingIncomingInvites = []
        monitoredProfiles = []
    }

    // MARK: - Profil & Partage explicite

    func setTrackingEnabled(_ enabled: Bool) async throws {
        guard isConfigured else { throw FirebaseServiceError.notConfigured }
        guard let uid = currentUserId else { throw FirebaseServiceError.notAuthenticated }
        try await Firestore.firestore()
            .collection("users")
            .document(uid)
            .updateData(["trackingEnabled": enabled])
    }

    func saveFCMToken(_ token: String) async {
        guard isConfigured, let uid = currentUserId, !token.isEmpty else { return }
        do {
            try await Firestore.firestore()
                .collection("users")
                .document(uid)
                .collection("private")
                .document("push")
                .setData([
                    "fcmToken": token,
                    "updatedAt": FieldValue.serverTimestamp(),
                ], merge: true)
        } catch {
            AppLogger.network.error("Échec enregistrement token FCM : \(error.localizedDescription, privacy: .public)")
        }
    }

    // MARK: - Localisation, Appareil & Alertes

    func uploadLocation(_ location: Location) async throws {
        guard isConfigured else { throw FirebaseServiceError.notConfigured }
        guard let uid = currentUserId else { throw FirebaseServiceError.notAuthenticated }
        guard location.isValidCoordinate else { return }

        let payload = Location(
            locationId: location.locationId,
            userId: uid,
            latitude: location.latitude,
            longitude: location.longitude,
            accuracy: location.accuracy,
            altitude: location.altitude,
            speed: location.speed,
            course: location.course,
            timestamp: location.timestamp,
            source: location.source
        )

        try Firestore.firestore()
            .collection("locations")
            .document(payload.locationId)
            .setData(from: payload)
    }

    func uploadDeviceStatus(_ device: Device) async throws {
        guard isConfigured else { throw FirebaseServiceError.notConfigured }
        guard let uid = currentUserId else { throw FirebaseServiceError.notAuthenticated }

        let payload = Device(
            deviceId: device.deviceId,
            userId: uid,
            batteryLevel: device.batteryLevel,
            isLowPowerModeEnabled: device.isLowPowerModeEnabled,
            connectivityStatus: device.connectivityStatus,
            lastUpdate: device.lastUpdate,
            deviceType: device.deviceType
        )

        try Firestore.firestore()
            .collection("devices")
            .document("\(uid)_\(payload.deviceId)")
            .setData(from: payload, merge: true)
    }

    func createEmergency(_ emergency: Emergency) async throws -> Emergency {
        guard isConfigured else { throw FirebaseServiceError.notConfigured }
        guard let uid = currentUserId else { throw FirebaseServiceError.notAuthenticated }

        var synced = Emergency(
            eventId: emergency.eventId,
            userId: uid,
            eventType: emergency.eventType,
            certainty: emergency.certainty,
            status: .dispatchedPendingAck,
            latitude: emergency.latitude,
            longitude: emergency.longitude,
            accuracy: emergency.accuracy,
            locationTimestamp: emergency.locationTimestamp,
            createdAt: emergency.createdAt,
            acknowledged: false,
            acknowledgedBy: nil,
            acknowledgedAt: nil,
            notes: emergency.notes
        )

        try Firestore.firestore()
            .collection("emergencies")
            .document(synced.eventId)
            .setData(from: synced)

        synced.status = .dispatchedPendingAck
        return synced
    }

    func updateEmergencyStatus(eventId: String, status: EmergencyStatus) async throws {
        guard isConfigured else { throw FirebaseServiceError.notConfigured }
        guard currentUserId != nil else { throw FirebaseServiceError.notAuthenticated }
        try await Firestore.firestore()
            .collection("emergencies")
            .document(eventId)
            .updateData(["status": status.rawValue])
    }

    func acknowledgeEmergency(eventId: String) async throws {
        guard isConfigured else { throw FirebaseServiceError.notConfigured }
        guard let uid = currentUserId else { throw FirebaseServiceError.notAuthenticated }
        try await Firestore.firestore()
            .collection("emergencies")
            .document(eventId)
            .updateData([
                "acknowledged": true,
                "acknowledgedBy": uid,
                "acknowledgedAt": FieldValue.serverTimestamp(),
                "status": EmergencyStatus.acknowledged.rawValue,
            ])
    }

    // MARK: - Contacts d'urgence (via Cloud Functions)

    func inviteEmergencyContact(email: String, relationLabel: String) async throws {
        guard isConfigured else { throw FirebaseServiceError.notConfigured }
        guard currentUserId != nil else { throw FirebaseServiceError.notAuthenticated }
        guard Validators.isValidEmail(email) else {
            throw FirebaseServiceError.invalidInput("Adresse e-mail du proche invalide.")
        }

        let payload: [String: String] = [
            "targetEmail": email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
            "relationLabel": relationLabel.trimmingCharacters(in: .whitespacesAndNewlines),
        ]
        _ = try await Functions.functions().httpsCallable("inviteEmergencyContact").call(payload)
    }

    func respondToInvite(inviteId: String, accept: Bool) async throws {
        guard isConfigured else { throw FirebaseServiceError.notConfigured }
        guard currentUserId != nil else { throw FirebaseServiceError.notAuthenticated }

        let payload: [String: Any] = [
            "inviteId": inviteId,
            "accept": accept,
        ]
        _ = try await Functions.functions().httpsCallable("respondToContactInvite").call(payload)
    }

    func revokeEmergencyContact(contactUserId: String) async throws {
        guard isConfigured else { throw FirebaseServiceError.notConfigured }
        guard currentUserId != nil else { throw FirebaseServiceError.notAuthenticated }
        _ = try await Functions.functions()
            .httpsCallable("revokeEmergencyContact")
            .call(["contactUserId": contactUserId])
    }

    // MARK: - Écoute temps réel côté Proche

    func observeMonitoredPerson(
        userId: String,
        onLocation: @escaping @MainActor (Location?) -> Void,
        onEmergencies: @escaping @MainActor ([Emergency]) -> Void,
        onDevice: @escaping @MainActor (Device?) -> Void
    ) {
        monitoredListenerBag.removeAll()
        guard isConfigured else { return }

        let db = Firestore.firestore()

        let locListener = db.collection("locations")
            .whereField("userId", isEqualTo: userId)
            .order(by: "timestamp", descending: true)
            .limit(to: 1)
            .addSnapshotListener { snapshot, error in
                if let error {
                    AppLogger.network.error("Erreur listener location proche : \(error.localizedDescription, privacy: .public)")
                    return
                }
                let latest = try? snapshot?.documents.first?.data(as: Location.self)
                Task { @MainActor in
                    onLocation(latest)
                }
            }

        let emergencyListener = db.collection("emergencies")
            .whereField("userId", isEqualTo: userId)
            .order(by: "createdAt", descending: true)
            .limit(to: 15)
            .addSnapshotListener { snapshot, error in
                if let error {
                    AppLogger.network.error("Erreur listener urgences proche : \(error.localizedDescription, privacy: .public)")
                    return
                }
                let items = snapshot?.documents.compactMap { try? $0.data(as: Emergency.self) } ?? []
                Task { @MainActor in
                    onEmergencies(items)
                }
            }

        let deviceListener = db.collection("devices")
            .whereField("userId", isEqualTo: userId)
            .limit(to: 1)
            .addSnapshotListener { snapshot, error in
                if let error {
                    AppLogger.network.error("Erreur listener device proche : \(error.localizedDescription, privacy: .public)")
                    return
                }
                let device = try? snapshot?.documents.first?.data(as: Device.self)
                Task { @MainActor in
                    onDevice(device)
                }
            }

        monitoredListenerBag.add(locListener)
        monitoredListenerBag.add(emergencyListener)
        monitoredListenerBag.add(deviceListener)
    }

    // MARK: - Listeners internes

    private func observeAuthChanges() {
        _ = Auth.auth().addStateDidChangeListener { [weak self] _, user in
            let uid = user?.uid
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.currentUserId = uid
                if let uid {
                    self.startUserListeners(uid: uid)
                } else {
                    self.listenerBag.removeAll()
                    self.monitoredListenerBag.removeAll()
                    self.currentUserProfile = nil
                    self.pendingIncomingInvites = []
                    self.monitoredProfiles = []
                }
            }
        }
    }

    private func startUserListeners(uid: String) {
        listenerBag.removeAll()
        let db = Firestore.firestore()

        let userReg = db.collection("users").document(uid)
            .addSnapshotListener { [weak self] snapshot, error in
                if let error {
                    Task { @MainActor [weak self] in
                        self?.lastErrorMessage = error.localizedDescription
                    }
                    return
                }
                let profile = try? snapshot?.data(as: User.self)
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.currentUserProfile = profile
                    if let monitoredIds = profile?.monitoredUserIds {
                        await self.refreshMonitoredProfiles(ids: monitoredIds)
                    }
                }
            }

        let inviteReg = db.collection("contactInvites")
            .whereField("toUserId", isEqualTo: uid)
            .whereField("status", isEqualTo: "pending")
            .addSnapshotListener { [weak self] snapshot, _ in
                let invites = snapshot?.documents.compactMap { try? $0.data(as: ContactInvite.self) } ?? []
                Task { @MainActor [weak self] in
                    self?.pendingIncomingInvites = invites
                }
            }

        listenerBag.add(userReg)
        listenerBag.add(inviteReg)
    }

    private func refreshMonitoredProfiles(ids: [String]) async {
        guard isConfigured, !ids.isEmpty else {
            monitoredProfiles = []
            return
        }

        let db = Firestore.firestore()
        var profiles: [User] = []
        for id in ids {
            if let doc = try? await db.collection("users").document(id).getDocument(),
               let user = try? doc.data(as: User.self) {
                profiles.append(user)
            }
        }
        monitoredProfiles = profiles
    }
}
