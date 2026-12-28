import CoreMotion
import Foundation

/// Échantillon normalisé de mouvement issu de Core Motion.
struct MotionSample: Equatable, Sendable {
    let timestamp: Date
    let totalAccelerationG: Double
    let userAccelerationG: Double
    let gravityX: Double
    let gravityY: Double
    let gravityZ: Double
    let rotationRateRadPerSec: Double
}

@MainActor
protocol MotionProviding: AnyObject {
    var isMonitoring: Bool { get }
    var isSensorAvailable: Bool { get }
    var sensorDescription: String { get }
    func startMonitoring(onSample: @escaping @MainActor (MotionSample) -> Void)
    func stopMonitoring()
}

/// Service d'acquisition des capteurs inertiels via Core Motion (accéléromètre, gyroscope, deviceMotion).
@MainActor
final class MotionService: ObservableObject, MotionProviding {
    @Published private(set) var isMonitoring: Bool = false
    @Published private(set) var isSensorAvailable: Bool = false
    @Published private(set) var sensorDescription: String = "Vérification capteurs..."

    private let motionManager = CMMotionManager()
    private let motionQueue: OperationQueue = {
        let queue = OperationQueue()
        queue.name = "com.safetrack.coremotion"
        queue.maxConcurrentOperationCount = 1
        queue.qualityOfService = .userInitiated
        return queue
    }()

    private let sampleInterval: TimeInterval = 1.0 / 50.0 // 50 Hz

    init() {
        refreshSensorAvailability()
    }

    func refreshSensorAvailability() {
        if motionManager.isDeviceMotionAvailable {
            isSensorAvailable = true
            sensorDescription = "Capteurs fusionnés disponibles (accéléromètre + gyroscope)"
        } else if motionManager.isAccelerometerAvailable {
            isSensorAvailable = true
            sensorDescription = "Accéléromètre seul disponible (orientation approximative)"
        } else {
            isSensorAvailable = false
            sensorDescription = "Capteurs de mouvement indisponibles (ex. Simulateur)"
        }
    }

    func startMonitoring(onSample: @escaping @MainActor (MotionSample) -> Void) {
        refreshSensorAvailability()
        guard isSensorAvailable else {
            isMonitoring = false
            return
        }
        guard !isMonitoring else { return }

        if motionManager.isDeviceMotionAvailable {
            motionManager.deviceMotionUpdateInterval = sampleInterval
            motionManager.startDeviceMotionUpdates(using: .xArbitraryZVertical, to: motionQueue) { [weak self] data, error in
                if let error {
                    AppLogger.emergency.error("Erreur CoreMotion deviceMotion : \(error.localizedDescription, privacy: .public)")
                    return
                }
                guard let data else { return }
                let sample = Self.mapDeviceMotion(data)
                Task { @MainActor [weak self] in
                    guard self?.isMonitoring == true else { return }
                    onSample(sample)
                }
            }
            isMonitoring = true
        } else if motionManager.isAccelerometerAvailable {
            motionManager.accelerometerUpdateInterval = sampleInterval
            motionManager.startAccelerometerUpdates(to: motionQueue) { [weak self] data, error in
                if let error {
                    AppLogger.emergency.error("Erreur CoreMotion accéléromètre : \(error.localizedDescription, privacy: .public)")
                    return
                }
                guard let data else { return }
                let sample = Self.mapAccelerometer(data)
                Task { @MainActor [weak self] in
                    guard self?.isMonitoring == true else { return }
                    onSample(sample)
                }
            }
            isMonitoring = true
        }
    }

    func stopMonitoring() {
        if motionManager.isDeviceMotionActive {
            motionManager.stopDeviceMotionUpdates()
        }
        if motionManager.isAccelerometerActive {
            motionManager.stopAccelerometerUpdates()
        }
        isMonitoring = false
    }

    private nonisolated static func mapDeviceMotion(_ motion: CMDeviceMotion) -> MotionSample {
        let user = motion.userAcceleration
        let grav = motion.gravity
        let rot = motion.rotationRate

        let totalX = user.x + grav.x
        let totalY = user.y + grav.y
        let totalZ = user.z + grav.z

        let totalG = sqrt(totalX * totalX + totalY * totalY + totalZ * totalZ)
        let userG = sqrt(user.x * user.x + user.y * user.y + user.z * user.z)
        let rotMag = sqrt(rot.x * rot.x + rot.y * rot.y + rot.z * rot.z)

        return MotionSample(
            timestamp: Date(),
            totalAccelerationG: totalG,
            userAccelerationG: userG,
            gravityX: grav.x,
            gravityY: grav.y,
            gravityZ: grav.z,
            rotationRateRadPerSec: rotMag
        )
    }

    private nonisolated static func mapAccelerometer(_ data: CMAccelerometerData) -> MotionSample {
        let acc = data.acceleration
        let totalG = sqrt(acc.x * acc.x + acc.y * acc.y + acc.z * acc.z)
        // Approximation sans gyroscope : différence à 1 G.
        let userG = abs(totalG - 1.0)

        return MotionSample(
            timestamp: Date(),
            totalAccelerationG: totalG,
            userAccelerationG: userG,
            gravityX: acc.x,
            gravityY: acc.y,
            gravityZ: acc.z,
            rotationRateRadPerSec: 0
        )
    }
}
