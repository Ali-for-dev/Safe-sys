import SwiftUI

/// Écran plein écran de confirmation anti-faux-positifs lorsqu'une chute potentielle est détectée.
struct FallConfirmationView: View {
    @ObservedObject var detectionManager: EmergencyDetectionManager

    var body: some View {
        ZStack {
            SafeTrackTheme.midnightBlue.ignoresSafeArea()

            VStack(spacing: 24) {
                Spacer()

                Image(systemName: "figure.fall")
                    .font(.system(size: 72))
                    .foregroundStyle(SafeTrackTheme.warningAmber)

                Text("Chute potentielle détectée")
                    .font(.title.bold())
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.white)

                if case .awaitingUserConfirmation(let remaining) = detectionManager.state {
                    Text("\(remaining)")
                        .font(.system(size: 76, weight: .black, design: .rounded))
                        .foregroundStyle(SafeTrackTheme.emergencyRed)

                    Text("Une alerte automatique sera déclenchée à la fin du compte à rebours si vous ne répondez pas.")
                        .font(.subheadline)
                        .multilineTextAlignment(.center)
                        .foregroundStyle(SafeTrackTheme.secondaryText)
                        .padding(.horizontal)
                }

                Spacer()

                Button {
                    detectionManager.confirmUserIsSafe()
                } label: {
                    Text("JE VAIS BIEN (ANNULER)")
                        .font(.headline.bold())
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 20)
                        .background(SafeTrackTheme.normalGreen)
                        .foregroundStyle(.white)
                        .clipShape(RoundedRectangle(cornerRadius: 16))
                }

                Button {
                    detectionManager.confirmEmergencyNow()
                } label: {
                    Text("ENVOYER SOS MAINTENANT")
                        .font(.headline.bold())
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 16)
                        .background(SafeTrackTheme.emergencyRed)
                        .foregroundStyle(.white)
                        .clipShape(RoundedRectangle(cornerRadius: 16))
                }
            }
            .padding(24)
        }
        .interactiveDismissDisabled()
    }
}
