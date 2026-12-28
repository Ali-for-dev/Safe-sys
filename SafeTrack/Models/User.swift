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

/// Représente un utilisateur SafeTrack (aligné avec la collection Firestore `users`).
struct User: Identifiable, Codable, Equatable, Sendable {
    var id: String { userId }
    let userId: String
    var displayName: String
    var email: String
    var emergencyContacts: [EmergencyContact]
    var trackingEnabled: Bool
    var createdAt: Date

    static func localPreview() -> User {
        User(
            userId: "local-user-phase1",
            displayName: "Utilisateur SafeTrack",
            email: "",
            emergencyContacts: [],
            trackingEnabled: false,
            createdAt: Date()
        )
    }
}
