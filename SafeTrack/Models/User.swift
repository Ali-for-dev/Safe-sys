import Foundation

/// Représente un contact d'urgence autorisé par l'utilisateur.
struct EmergencyContact: Identifiable, Codable, Equatable, Sendable {
    var id: String { contactId }
    let contactId: String
    var displayName: String
    var relationLabel: String
    var isAccepted: Bool
    var addedAt: Date
}

/// Code d'invitation sécurisé pour associer un proche sur le plan Firebase Spark gratuit.
struct ContactInvite: Identifiable, Codable, Equatable, Sendable {
    var id: String { inviteId }
    let inviteId: String
    let fromUserId: String
    let fromDisplayName: String
    var toUserId: String?
    var toDisplayName: String?
    let relationLabel: String
    var status: String
    let createdAt: Date?
}

/// Représente un utilisateur SafeTrack (aligné avec la collection Firestore `users`).
struct User: Identifiable, Codable, Equatable, Sendable {
    var id: String { userId }
    let userId: String
    var displayName: String
    var email: String
    var emergencyContacts: [EmergencyContact]
    var emergencyContactIds: [String]
    var monitoredUserIds: [String]
    var trackingEnabled: Bool
    var createdAt: Date

    init(
        userId: String,
        displayName: String,
        email: String,
        emergencyContacts: [EmergencyContact] = [],
        emergencyContactIds: [String] = [],
        monitoredUserIds: [String] = [],
        trackingEnabled: Bool = false,
        createdAt: Date = Date()
    ) {
        self.userId = userId
        self.displayName = displayName
        self.email = email
        self.emergencyContacts = emergencyContacts
        self.emergencyContactIds = emergencyContactIds
        self.monitoredUserIds = monitoredUserIds
        self.trackingEnabled = trackingEnabled
        self.createdAt = createdAt
    }

    static func localPreview() -> User {
        User(
            userId: Constants.App.localUserId,
            displayName: "Utilisateur SafeTrack",
            email: "",
            emergencyContacts: [],
            emergencyContactIds: [],
            monitoredUserIds: [],
            trackingEnabled: false,
            createdAt: Date()
        )
    }
}
