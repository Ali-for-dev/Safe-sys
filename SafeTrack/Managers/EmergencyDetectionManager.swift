import Foundation
import UIKit

/// Paramètres configurables de l'algorithme expérimental de détection de chute.
struct FallDetectionConfig: Codable, Equatable, Sendable {
    var isEnabled: Bool = false
    var impactThresholdG: Double = 2.6
    var orientationDeltaDegrees: Double = 45.0
    var stillnessWindowSeconds: TimeInterval = 6.0
    var stillnessMaxUserAccelG: Double = 0.25
    var confirmationTimeoutSeconds: Int = 20
    var cooldownSeconds: TimeInterval = 30.0

    static let storageKey = "safetrack.phase4.fallDetectionConfig"

    static func load() -> FallDetectionConfig {
        guard let data = UserDefaults.standard.data(forKey: storageKey),
              let decoded = try? JSONDecoder().decode(FallDetectionConfig.self, from: data) else {
            return FallDetectionConfig()
        }
        return decoded
    }

    func save() {
        if let data = try? JSONEncoder().encode(self) {
            UserDefaults.standard.set(data, forKey: Self.storageKey)
        }
    }
}

enum FallDetectionState: Equatable {
    case disabled
    case sensorsUnavailable
    case monitoring
    case evaluatingPostImpact
    case awaitingUserConfirmation(remainingSeconds: Int)
    case triggered(Emergency)

    var label: String {
        switch self {
        case .disabled:
            return "Détection automatique désactivée"
        case .sensorsUnavailable:
            return "Capteurs indisponibles sur cet appareil"
        case .monitoring:
            return "Surveillance expérimentale active"
        case .evaluatingPostImpact:
            return "Analyse post-impact en cours..."
        case .awaitingUserConfirmation(let seconds):
            return "Confirmation requise (\(seconds) s)"
        case .triggered:
            return "Alerte automatique déclenchée"
        }
    }
}

/// Algorithme expérimental multi-critères de détection de chute (Phase 4).
///
/// Critères requis avant de demander confirmation :
/// 1. Impact brutal (`totalAccelerationG >= impactThresholdG`)
/// 2. Changement significatif d'orientation (`angle >= orientationDeltaDegrees`) entre l'état pré-impact et post-impact
/// 3. Période d'immobilité soutenue après l'impact (`stillnessWindowSeconds`)
///
/// Une immobilité seule ne déclenche JAMAIS d'alerte.
@MainActor
final class EmergencyDetectionManager: ObservableObject {
    @Published private(set) var state: FallDetectionState = .disabled
    @Published var config: FallDetectionConfig {
        didSet {
            config.save()
            applyConfigChange()
        }
    }

    private let motionService: MotionProviding
    private let emergencyService: EmergencyService
    private let locationProvider: LocationProviding
    private let notificationService: NotificationService?

    private var baselineGravity: (x: Double, y: Double, z: Double)?
    private var preImpactGravity: (x: Double, y: Double, z: Double)?
    private var impactTimestamp: Date?
    private var lastNonStillTimestamp: Date?
    private var lastTriggerOrCancelDate: Date?
    private var confirmationTimer: Timer?
    private var remainingConfirmationSeconds: Int = 0

    init(
        motionService: MotionProviding,
        emergencyService: EmergencyService,
        locationProvider: LocationProviding,
        notificationService: NotificationService? = nil,
        initialConfig: FallDetectionConfig? = nil
    ) {
        self.motionService = motionService
        self.emergencyService = emergencyService
        self.locationProvider = locationProvider
        self.notificationService = notificationService
        self.config = initialConfig ?? FallDetectionConfig.load()

        applyConfigChange()
    }

    func confirmUserIsSafe() {
        confirmationTimer?.invalidate()
        confirmationTimer = nil
        resetImpactTracking()
        lastTriggerOrCancelDate = Date()
        state = config.isEnabled && motionService.isSensorAvailable ? .monitoring : .disabled
        AppLogger.emergency.info("Détection de chute infirmée par l'utilisateur (faux positif évité).")
    }

    func confirmEmergencyNow() {
        confirmationTimer?.invalidate()
        confirmationTimer = nil
        triggerAutoEmergency(certainty: .userConfirmed, notes: "Confirmée manuellement suite à détection de chute.")
    }

    /// Point d'entrée testable pour chaque échantillon Core Motion.
    func processSample(_ sample: MotionSample) {
        guard config.isEnabled else { return }

        if let cooldownStart = lastTriggerOrCancelDate,
           sample.timestamp.timeIntervalSince(cooldownStart) < config.cooldownSeconds {
            return
        }

        switch state {
        case .monitoring:
            // Met à jour la gravité de référence tant qu'aucun impact brutal n'est en cours.
            if sample.userAccelerationG < config.stillnessMaxUserAccelG {
                baselineGravity = (sample.gravityX, sample.gravityY, sample.gravityZ)
            }

            if sample.totalAccelerationG >= config.impactThresholdG {
                preImpactGravity = baselineGravity ?? (sample.gravityX, sample.gravityY, sample.gravityZ)
                impactTimestamp = sample.timestamp
                lastNonStillTimestamp = sample.timestamp
                state = .evaluatingPostImpact
                AppLogger.emergency.info("Impact brutal détecté (\(sample.totalAccelerationG, privacy: .public) G), analyse post-impact...")
            }

        case .evaluatingPostImpact:
            guard let impactTimestamp else {
                resetImpactTracking()
                state = .monitoring
                return
            }

            // Trop longtemps après l'impact avec toujours du mouvement : l'utilisateur est actif, on annule.
            let elapsedSinceImpact = sample.timestamp.timeIntervalSince(impactTimestamp)
            if sample.userAccelerationG > config.stillnessMaxUserAccelG {
                lastNonStillTimestamp = sample.timestamp
                if elapsedSinceImpact > config.stillnessWindowSeconds * 2.0 {
                    resetImpactTracking()
                    state = .monitoring
                }
                return
            }

            let stillDuration = sample.timestamp.timeIntervalSince(lastNonStillTimestamp ?? impactTimestamp)
            guard stillDuration >= config.stillnessWindowSeconds else { return }

            let orientationAngle = Self.angleDegrees(
                from: preImpactGravity ?? (sample.gravityX, sample.gravityY, sample.gravityZ),
                to: (sample.gravityX, sample.gravityY, sample.gravityZ)
            )

            if orientationAngle >= config.orientationDeltaDegrees {
                startConfirmationCountdown()
            } else {
                // Pas de changement significatif d'orientation (ex. téléphone posé brusquement) : faux positif filtré.
                resetImpactTracking()
                state = .monitoring
            }

        case .disabled, .sensorsUnavailable, .awaitingUserConfirmation, .triggered:
            break
        }
    }

    func handleConfirmationTimeoutForTesting() {
        guard case .awaitingUserConfirmation = state else { return }
        confirmationTimer?.invalidate()
        confirmationTimer = nil
        triggerAutoEmergency(
            certainty: .autoDetected,
            notes: "Chute probable détectée (impact + changement d'orientation + immobilité) sans réponse utilisateur."
        )
    }

    private func applyConfigChange() {
        confirmationTimer?.invalidate()
        confirmationTimer = nil
        resetImpactTracking()

        guard config.isEnabled else {
            motionService.stopMonitoring()
            state = .disabled
            return
        }

        guard motionService.isSensorAvailable else {
            motionService.stopMonitoring()
            state = .sensorsUnavailable
            return
        }

        state = .monitoring
        motionService.startMonitoring { [weak self] sample in
            self?.processSample(sample)
        }
    }

    private func startConfirmationCountdown() {
        resetImpactTracking()
        remainingConfirmationSeconds = max(5, config.confirmationTimeoutSeconds)
        state = .awaitingUserConfirmation(remainingSeconds: remainingConfirmationSeconds)

        let haptic = UINotificationFeedbackGenerator()
        haptic.notificationOccurred(.warning)

        Task {
            await notificationService?.presentLocalFallPrompt(timeoutSeconds: remainingConfirmationSeconds)
        }

        confirmationTimer?.invalidate()
        confirmationTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.tickConfirmation()
            }
        }
    }

    private func tickConfirmation() {
        remainingConfirmationSeconds -= 1
        if remainingConfirmationSeconds <= 0 {
            confirmationTimer?.invalidate()
            confirmationTimer = nil
            triggerAutoEmergency(
                certainty: .autoDetected,
                notes: "Chute probable détectée automatiquement (délai de confirmation expiré)."
            )
        } else {
            state = .awaitingUserConfirmation(remainingSeconds: remainingConfirmationSeconds)
        }
    }

    private func triggerAutoEmergency(certainty: EmergencyCertainty, notes: String) {
        lastTriggerOrCancelDate = Date()
        let created = emergencyService.triggerAutoFallEmergency(
            location: locationProvider.currentLocation,
            certainty: certainty,
            notes: notes
        )
        state = .triggered(created)
    }

    private func resetImpactTracking() {
        preImpactGravity = nil
        impactTimestamp = nil
        lastNonStillTimestamp = nil
    }

    private static func angleDegrees(
        from v1: (x: Double, y: Double, z: Double),
        to v2: (x: Double, y: Double, z: Double)
    ) -> Double {
        let mag1 = sqrt(v1.x * v1.x + v1.y * v1.y + v1.z * v1.z)
        let mag2 = sqrt(v2.x * v2.x + v2.y * v2.y + v2.z * v2.z)
        guard mag1 > 0.01, mag2 > 0.01 else { return 0 }

        let dot = (v1.x * v2.x + v1.y * v2.y + v1.z * v2.z) / (mag1 * mag2)
        let clamped = max(-1.0, min(1.0, dot))
        return acos(clamped) * 180.0 / .pi
    }
}
