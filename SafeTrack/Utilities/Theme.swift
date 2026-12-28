import SwiftUI

/// Identité visuelle SafeTrack : bleu nuit, rouge urgence, vert normal, contrastes élevés.
enum SafeTrackTheme {
    static let midnightBlue = Color(red: 13 / 255, green: 27 / 255, blue: 42 / 255)
    static let deepSlate = Color(red: 27 / 255, green: 38 / 255, blue: 59 / 255)
    static let cardSurface = Color(red: 33 / 255, green: 49 / 255, blue: 74 / 255)
    static let subtleBorder = Color.white.opacity(0.12)

    static let emergencyRed = Color(red: 220 / 255, green: 38 / 255, blue: 38 / 255)
    static let emergencyRedDark = Color(red: 153 / 255, green: 27 / 255, blue: 27 / 255)
    static let normalGreen = Color(red: 22 / 255, green: 163 / 255, blue: 74 / 255)
    static let warningAmber = Color(red: 217 / 255, green: 119 / 255, blue: 6 / 255)

    static let primaryText = Color.white
    static let secondaryText = Color(red: 190 / 255, green: 204 / 255, blue: 224 / 255)
}
