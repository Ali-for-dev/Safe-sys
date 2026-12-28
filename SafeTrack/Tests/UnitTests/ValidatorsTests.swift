import XCTest
@testable import SafeTrack

final class ValidatorsTests: XCTestCase {
    func testCoordinateValidation() {
        XCTAssertTrue(Validators.isValidCoordinate(latitude: 48.8566, longitude: 2.3522))
        XCTAssertFalse(Validators.isValidCoordinate(latitude: 95.0, longitude: 2.3522))
        XCTAssertFalse(Validators.isValidCoordinate(latitude: 48.8566, longitude: 185.0))
        XCTAssertFalse(Validators.isValidCoordinate(latitude: .nan, longitude: 2.0))
    }

    func testEmailAndDisplayNameValidation() {
        XCTAssertTrue(Validators.isValidEmail("proche@example.com"))
        XCTAssertFalse(Validators.isValidEmail("invalide"))
        XCTAssertFalse(Validators.isValidEmail("a b@example.com"))

        XCTAssertTrue(Validators.isValidDisplayName("Alex"))
        XCTAssertFalse(Validators.isValidDisplayName("A"))
    }

    func testDiscordWebhookURLValidation() {
        XCTAssertTrue(Validators.isValidDiscordWebhookURL("https://discord.com/api/webhooks/123456/abcdef"))
        XCTAssertFalse(Validators.isValidDiscordWebhookURL("http://discord.com/api/webhooks/123456/abcdef"))
        XCTAssertFalse(Validators.isValidDiscordWebhookURL("https://evil.example.com/api/webhooks/123/abc"))
        XCTAssertFalse(Validators.isValidDiscordWebhookURL("https://discord.com/channels/123"))
    }
}
