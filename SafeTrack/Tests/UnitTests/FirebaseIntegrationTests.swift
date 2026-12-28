import XCTest
@testable import SafeTrack

@MainActor
final class FirebaseIntegrationTests: XCTestCase {
    func testFirebaseServiceConfigurationMatchesPlistPresence() {
        let hasPlist = Bundle.main.path(forResource: "GoogleService-Info", ofType: "plist") != nil
        let autoService = FirebaseService(autoConfigure: true)
        XCTAssertEqual(autoService.isConfigured, hasPlist)

        let unconfiguredService = FirebaseService(autoConfigure: false)
        XCTAssertFalse(unconfiguredService.isConfigured)
        XCTAssertFalse(unconfiguredService.isAuthenticated)
    }

    func testSignInThrowsNotConfiguredWhenPlistIsMissing() async {
        let service = FirebaseService(autoConfigure: false)
        do {
            try await service.signIn(email: "test@example.com", password: "Password123!")
            XCTFail("Expected FirebaseServiceError.notConfigured")
        } catch let error as FirebaseServiceError {
            if case .notConfigured = error {
                // Attendu
            } else {
                XCTFail("Erreur inattendue : \(error)")
            }
        } catch {
            XCTFail("Type d'erreur inattendu : \(error)")
        }
    }

    func testUserModelCodableRoundTrip() throws {
        let contact = EmergencyContact(
            contactId: "c1",
            displayName: "Maman",
            relationLabel: "Mère",
            isAccepted: true,
            addedAt: Date(timeIntervalSince1970: 1_700_000_000)
        )
        let user = User(
            userId: "u1",
            displayName: "Ali",
            email: "ali@example.com",
            emergencyContacts: [contact],
            emergencyContactIds: ["c1"],
            monitoredUserIds: ["u2"],
            trackingEnabled: true,
            createdAt: Date(timeIntervalSince1970: 1_700_000_000)
        )

        let data = try JSONEncoder().encode(user)
        let decoded = try JSONDecoder().decode(User.self, from: data)
        XCTAssertEqual(decoded, user)
    }
}
