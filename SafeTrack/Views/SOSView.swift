import SwiftUI

struct SOSView: View {
    @ObservedObject var viewModel: EmergencyViewModel

    var body: some View {
        NavigationStack {
            ZStack {
                SafeTrackTheme.midnightBlue.ignoresSafeArea()

                VStack(spacing: 24) {
                    Spacer()
                    contentForPhase
                    Spacer()
                    locationFooter
                }
                .padding()
            }
            .navigationTitle("Alerte SOS")
            .toolbarColorScheme(.dark, for: .navigationBar)
        }
    }

    @ViewBuilder
    private var contentForPhase: some View {
        switch viewModel.phase {
        case .idle:
            holdButtonView(progress: 0)
        case .holding(let progress):
            holdButtonView(progress: progress)
        case .countdownToSend(let remainingSeconds):
            countdownCard(remainingSeconds: remainingSeconds)
        case .triggered(let emergency):
            activeEmergencyCard(emergency: emergency)
        }
    }

    private func holdButtonView(progress: Double) -> some View {
        VStack(spacing: 20) {
            Text("Maintenez appuyé pendant 2 secondes")
                .font(.headline)
                .foregroundStyle(SafeTrackTheme.primaryText)

            ZStack {
                Circle()
                    .stroke(Color.white.opacity(0.15), lineWidth: 14)
                    .frame(width: 220, height: 220)

                Circle()
                    .trim(from: 0, to: progress)
                    .stroke(Color.white, style: StrokeStyle(lineWidth: 14, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .frame(width: 220, height: 220)
                    .animation(.linear(duration: 0.05), value: progress)

                Circle()
                    .fill(
                        LinearGradient(
                            colors: [SafeTrackTheme.emergencyRed, SafeTrackTheme.emergencyRedDark],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .frame(width: 186, height: 186)
                    .scaleEffect(progress > 0 ? 0.96 : 1.0)

                VStack(spacing: 6) {
                    Text("SOS")
                        .font(.system(size: 46, weight: .black))
                        .foregroundStyle(.white)
                    Text(progress > 0 ? "Maintenez..." : "Appui long")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.9))
                }
            }
            .contentShape(Circle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { _ in
                        if case .idle = viewModel.phase {
                            viewModel.beginHold()
                        }
                    }
                    .onEnded { _ in
                        viewModel.cancelHold()
                    }
            )
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Bouton SOS. Maintenez pendant deux secondes pour déclencher une alerte.")

            Text("Un délai d'annulation de \(Constants.SOS.cancellationWindowSeconds) secondes s'affichera ensuite pour éviter tout déclenchement accidentel.")
                .font(.footnote)
                .multilineTextAlignment(.center)
                .foregroundStyle(SafeTrackTheme.secondaryText)
                .padding(.horizontal)
        }
    }

    private func countdownCard(remainingSeconds: Int) -> some View {
        VStack(spacing: 20) {
            Text("Déclenchement dans")
                .font(.title3.weight(.semibold))
                .foregroundStyle(.white)

            Text("\(remainingSeconds)")
                .font(.system(size: 72, weight: .black, design: .rounded))
                .foregroundStyle(SafeTrackTheme.emergencyRed)

            Button {
                viewModel.cancelPendingSOS()
            } label: {
                Text("ANNULER L'ALERTE")
                    .font(.headline.bold())
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 18)
                    .background(SafeTrackTheme.normalGreen)
                    .foregroundStyle(.white)
                    .clipShape(RoundedRectangle(cornerRadius: 14))
            }

            Button {
                viewModel.confirmImmediately()
            } label: {
                Text("Confirmer maintenant")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .background(SafeTrackTheme.emergencyRed)
                    .foregroundStyle(.white)
                    .clipShape(RoundedRectangle(cornerRadius: 14))
            }
        }
        .padding(24)
        .background(SafeTrackTheme.cardSurface)
        .clipShape(RoundedRectangle(cornerRadius: 20))
    }

    private func activeEmergencyCard(emergency: Emergency) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(SafeTrackTheme.emergencyRed)
                Text(emergency.eventType.displayTitle)
                    .font(.title3.bold())
                    .foregroundStyle(.white)
            }

            Group {
                LabeledContent("Certitude", value: emergency.certainty.label)
                LabeledContent("Statut réel", value: emergency.status.label)
                LabeledContent("Créée à", value: emergency.createdAt.formatted(date: .omitted, time: .standard))
                if let lat = emergency.latitude, let lon = emergency.longitude {
                    LabeledContent("Position", value: String(format: "%.5f, %.5f", lat, lon))
                } else {
                    LabeledContent("Position", value: "Indisponible")
                }
            }
            .font(.subheadline)
            .foregroundStyle(SafeTrackTheme.secondaryText)

            Text("Information importante (Phase 1) : cette alerte est enregistrée localement. La transmission aux proches (Firebase / APNs) et via Discord sera connectée en Phase 2 et Phase finale.")
                .font(.caption)
                .foregroundStyle(SafeTrackTheme.warningAmber)

            HStack(spacing: 12) {
                Button {
                    viewModel.cancelActiveEmergency()
                } label: {
                    Text("Annuler (fausse alerte)")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(SafeTrackTheme.deepSlate)
                        .foregroundStyle(.white)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                }

                Button {
                    viewModel.resolveActiveEmergency()
                } label: {
                    Text("Clôturer")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(SafeTrackTheme.normalGreen)
                        .foregroundStyle(.white)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                }
            }
        }
        .padding(20)
        .background(SafeTrackTheme.cardSurface)
        .overlay(
            RoundedRectangle(cornerRadius: 18)
                .stroke(SafeTrackTheme.emergencyRed, lineWidth: 1.5)
        )
        .clipShape(RoundedRectangle(cornerRadius: 18))
    }

    private var locationFooter: some View {
        HStack {
            Image(systemName: "location.fill")
                .foregroundStyle(viewModel.lastKnownLocation != nil ? SafeTrackTheme.normalGreen : SafeTrackTheme.warningAmber)
            if let loc = viewModel.lastKnownLocation {
                Text(String(format: "Dernier GPS : %.5f, %.5f (±%dm)", loc.latitude, loc.longitude, Int(loc.accuracy.rounded())))
                    .font(.caption)
                    .foregroundStyle(SafeTrackTheme.secondaryText)
            } else {
                Text("Aucune coordonnée GPS acquise pour le moment.")
                    .font(.caption)
                    .foregroundStyle(SafeTrackTheme.secondaryText)
            }
        }
    }
}
