import FirebaseAuth
import FirebaseCore
import FirebaseFirestore
import Foundation

enum FirebaseConfigurationState: Equatable {
    case unconfigured
    case configured
}

enum FirebaseServiceError: LocalizedError {
    case notConfigured
    case notAuthenticated
    case invalidInput(String)
    case inviteNotFound
    case inviteUnavailable

    var errorDescription: String? {
        switch self {
        case .notConfigured:
            return "Firebase n'est pas encore configuré (fichier GoogleService-Info.plist absent)."
        case .notAuthenticated:
            return "Vous devez être connecté pour effectuer cette action."
        case .invalidInput(let message):
            return message
        case .inviteNotFound:
            return "Code d'invitation introuvable."
        case .inviteUnavailable:
            return "Ce code d'invitation n'est plus valide ou vous appartient déjà."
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

/// Service central d'authentification et de synchronisation Firestore (compatible plan Firebase Spark gratuit).
@MainActor
final class FirebaseService: ObservableObject {
    @Published private(set) var configurationState: FirebaseConfigurationState = .unconfigured
    @Published private(set) var currentUserId: String?
    @Published private(set) var currentUserProfile: User?
    @Published private(set) var outgoingInvites: [ContactInvite] = []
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
        outgoingInvites = []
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

        let synced = Emergency(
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

    // MARK: - Contacts d'urgence par code (100 % compatible plan Spark gratuit)

    func createInviteCode(relationLabel: String) async throws -> String {
        guard isConfigured else { throw FirebaseServiceError.notConfigured }
        guard let uid = currentUserId else { throw FirebaseServiceError.notAuthenticated }

        let code = Self.generateInviteCode()
        let displayName = currentUserProfile?.displayName ?? Auth.auth().currentUser?.displayName ?? "Utilisateur SafeTrack"
        let cleanLabel = relationLabel.trimmingCharacters(in: .whitespacesAndNewlines)

        let invite = ContactInvite(
            inviteId: code,
            fromUserId: uid,
            fromDisplayName: displayName,
            toUserId: nil,
            toDisplayName: nil,
            relationLabel: cleanLabel.isEmpty ? "Proche" : cleanLabel,
            status: "pending",
            createdAt: Date()
        )

        try Firestore.firestore()
            .collection("contactInvites")
            .document(code)
            .setData(from: invite)

        return code
    }

    func redeemInviteCode(_ rawCode: String) async throws {
        guard isConfigured else { throw FirebaseServiceError.notConfigured }
        guard let uid = currentUserId else { throw FirebaseServiceError.notAuthenticated }

        let code = rawCode.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard code.count >= 6 else {
            throw FirebaseServiceError.invalidInput("Code d'invitation invalide.")
        }

        let db = Firestore.firestore()
        let inviteRef = db.collection("contactInvites").document(code)
        let snapshot = try await inviteRef.getDocument()
        guard snapshot.exists, let invite = try? snapshot.data(as: ContactInvite.self) else {
            throw FirebaseServiceError.inviteNotFound
        }
        guard invite.status == "pending", invite.fromUserId != uid else {
            throw FirebaseServiceError.inviteUnavailable
        }

        let myName = currentUserProfile?.displayName ?? Auth.auth().currentUser?.displayName ?? "Proche"

        try await inviteRef.updateData([
            "status": "accepted",
            "toUserId": uid,
            "toDisplayName": myName,
        ])

        try await db.collection("users").document(uid).updateData([
            "monitoredUserIds": FieldValue.arrayUnion([invite.fromUserId]),
        ])
    }

    func revokeEmergencyContact(contactUserId: String) async throws {
        guard isConfigured else { throw FirebaseServiceError.notConfigured }
        guard let uid = currentUserId else { throw FirebaseServiceError.notAuthenticated }

        let existing = currentUserProfile?.emergencyContacts ?? []
        let updatedContacts = existing.filter { $0.contactId != contactUserId }
        let updatedIds = updatedContacts.map { $0.contactId }
        let encodedContacts = try updatedContacts.map { try Firestore.Encoder().encode($0) }

        try await Firestore.firestore()
            .collection("users")
            .document(uid)
            .updateData([
                "emergencyContacts": encodedContacts,
                "emergencyContactIds": updatedIds,
            ])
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

    // MARK: - Listeners internes & Finalisation des invitations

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
                    self.outgoingInvites = []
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
            .whereField("fromUserId", isEqualTo: uid)
            .addSnapshotListener { [weak self] snapshot, _ in
                let invites = snapshot?.documents.compactMap { try? $0.data(as: ContactInvite.self) } ?? []
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.outgoingInvites = invites
                    await self.finalizeAcceptedInvites(invites, ownerUid: uid)
                }
            }

        listenerBag.add(userReg)
        listenerBag.add(inviteReg)
    }

    private func finalizeAcceptedInvites(_ invites: [ContactInvite], ownerUid: String) async {
        let accepted = invites.filter { $0.status == "accepted" && $0.toUserId != nil }
        guard !accepted.isEmpty else { return }

        let db = Firestore.firestore()
        var currentContacts = currentUserProfile?.emergencyContacts ?? []
        var changed = false

        for invite in accepted {
            guard let contactUid = invite.toUserId else { continue }
            if !currentContacts.contains(where: { $0.contactId == contactUid }) {
                currentContacts.append(
                    EmergencyContact(
                        contactId: contactUid,
                        displayName: invite.toDisplayName ?? "Proche",
                        relationLabel: invite.relationLabel,
                        isAccepted: true,
                        addedAt: Date()
                    )
                )
                changed = true
            }
            try? await db.collection("contactInvites").document(invite.inviteId).updateData([
                "status": "linked",
            ])
        }

        if changed {
            let ids = currentContacts.map { $0.contactId }
            if let encoded = try? currentContacts.map({ try Firestore.Encoder().encode($0) }) {
                try? await db.collection("users").document(ownerUid).updateData([
                    "emergencyContacts": encoded,
                    "emergencyContactIds": ids,
                ])
            }
        }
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

    private static func generateInviteCode() -> String {
        let alphabet = Array("ABCDEFGHJKLMNPQRSTUVWXYZ23456789")
        let suffix = String((0..<6).compactMap { _ in alphabet.randomElement() })
        return "ST-\(suffix)"
    }
}

extension FirebaseService: CloudSyncTransport {
    func sendLocation(_ location: Location) async throws {
        try await uploadLocation(location)
    }

    func sendEmergency(_ emergency: Emergency) async throws -> Emergency {
        try await createEmergency(emergency)
    }
}
