import Foundation

enum Validators {
    static func isValidCoordinate(latitude: Double, longitude: Double) -> Bool {
        latitude.isFinite &&
        longitude.isFinite &&
        (-90.0...90.0).contains(latitude) &&
        (-180.0...180.0).contains(longitude)
    }

    static func isValidEmail(_ email: String) -> Bool {
        let trimmed = email.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.contains("@"), !trimmed.contains(" ") else {
            return false
        }
        let parts = trimmed.split(separator: "@")
        guard parts.count == 2, !parts[0].isEmpty, parts[1].contains(".") else {
            return false
        }
        return true
    }

    static func isValidDisplayName(_ name: String) -> Bool {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.count >= 2 && trimmed.count <= 60
    }

    /// Validation prête pour la configuration serveur du futur canal Webhook Discord.
    static func isValidDiscordWebhookURL(_ rawURL: String) -> Bool {
        guard let url = URL(string: rawURL.trimmingCharacters(in: .whitespacesAndNewlines)),
              url.scheme == "https",
              let host = url.host?.lowercased(),
              host == "discord.com" || host == "discordapp.com" else {
            return false
        }
        return url.path.hasPrefix("/api/webhooks/")
    }
}
