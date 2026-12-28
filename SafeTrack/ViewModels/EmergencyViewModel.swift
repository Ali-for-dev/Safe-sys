import Combine
import Foundation
import UIKit

enum SOSInteractionPhase: Equatable {
    case idle
    case holding(progress: Double)
    case countdownToSend(remainingSeconds: Int)
    case triggered(Emergency)
}

@MainActor
final class EmergencyViewModel: ObservableObject {
    @Published private(set) var phase: SOSInteractionPhase = .idle
    @Published private(set) var lastKnownLocation: Location?

    private let emergencyService: EmergencyService
    private let locationService: LocationProviding
    private var holdTimer: Timer?
    private var countdownTimer: Timer?
    private var holdStartDate: Date?
    private var remainingCountdownSeconds: Int = 0
    private var cancellables = Set<AnyCancellable>()

    init(emergencyService: EmergencyService, locationService: LocationService) {
        self.emergencyService = emergencyService
        self.locationService = locationService

        locationService.$currentLocation
            .assign(to: &$lastKnownLocation)

        if let active = emergencyService.activeEmergency {
            self.phase = .triggered(active)
        }
    }

    /// Utilisé dans les tests unitaires avec un fournisseur injecté.
    init(emergencyService: EmergencyService, locationProvider: LocationProviding) {
        self.emergencyService = emergencyService
        self.locationService = locationProvider
        self.lastKnownLocation = locationProvider.currentLocation
        if let active = emergencyService.activeEmergency {
            self.phase = .triggered(active)
        }
    }

    func beginHold() {
        guard case .idle = phase else { return }
        holdStartDate = Date()
        phase = .holding(progress: 0)

        let generator = UIImpactFeedbackGenerator(style: .medium)
        generator.impactOccurred()

        holdTimer?.invalidate()
        holdTimer = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.updateHoldProgress()
            }
        }
    }

    func cancelHold() {
        guard case .holding = phase else { return }
        holdTimer?.invalidate()
        holdTimer = nil
        holdStartDate = nil
        phase = .idle
    }

    func cancelPendingSOS() {
        countdownTimer?.invalidate()
        countdownTimer = nil
        phase = .idle
        AppLogger.emergency.info("Déclenchement SOS annulé pendant le compte à rebours.")
    }

    func confirmImmediately() {
        countdownTimer?.invalidate()
        countdownTimer = nil
        finalizeSOS()
    }

    func cancelActiveEmergency() {
        guard case .triggered(let emergency) = phase else { return }
        emergencyService.cancelEmergency(eventId: emergency.eventId)
        phase = .idle
    }

    func resolveActiveEmergency() {
        guard case .triggered(let emergency) = phase else { return }
        emergencyService.resolveEmergency(eventId: emergency.eventId)
        phase = .idle
    }

    private func updateHoldProgress() {
        guard let holdStartDate else { return }
        let elapsed = Date().timeIntervalSince(holdStartDate)
        let progress = min(1.0, elapsed / Constants.SOS.holdDurationSeconds)
        if progress >= 1.0 {
            holdTimer?.invalidate()
            holdTimer = nil
            self.holdStartDate = nil
            startCancellationCountdown()
        } else {
            phase = .holding(progress: progress)
        }
    }

    private func startCancellationCountdown() {
        let feedback = UINotificationFeedbackGenerator()
        feedback.notificationOccurred(.warning)

        remainingCountdownSeconds = Constants.SOS.cancellationWindowSeconds
        phase = .countdownToSend(remainingSeconds: remainingCountdownSeconds)

        countdownTimer?.invalidate()
        countdownTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.tickCountdown()
            }
        }
    }

    private func tickCountdown() {
        remainingCountdownSeconds -= 1
        if remainingCountdownSeconds <= 0 {
            countdownTimer?.invalidate()
            countdownTimer = nil
            finalizeSOS()
        } else {
            phase = .countdownToSend(remainingSeconds: remainingCountdownSeconds)
        }
    }

    private func finalizeSOS() {
        let emergency = emergencyService.triggerManualSOS(location: locationService.currentLocation)
        phase = .triggered(emergency)
    }
}
