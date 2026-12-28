import CoreLocation
import Foundation

/// Niveaux de précision GPS configurables pour équilibrer fiabilité et batterie.
enum LocationPrecisionMode: String, CaseIterable, Identifiable, Codable {
    case high = "high"
    case balanced = "balanced"
    case batterySaver = "battery_saver"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .high: return "Haute précision (urgence / suivi actif)"
        case .balanced: return "Équilibrée (10 m)"
        case .batterySaver: return "Économie batterie (100 m)"
        }
    }

    var clAccuracy: CLLocationAccuracy {
        switch self {
        case .high: return kCLLocationAccuracyBest
        case .balanced: return kCLLocationAccuracyNearestTenMeters
        case .batterySaver: return kCLLocationAccuracyHundredMeters
        }
    }

    var distanceFilterMeters: CLLocationDistance {
        switch self {
        case .high: return 5
        case .balanced: return 20
        case .batterySaver: return 75
        }
    }
}

@MainActor
protocol LocationProviding: AnyObject {
    var currentLocation: Location? { get }
    var isUpdating: Bool { get }
    var precisionMode: LocationPrecisionMode { get set }
    var lastErrorMessage: String? { get }
    func startUpdating()
    func stopUpdating()
    func requestSingleUpdate()
}

/// Service d'acquisition GPS basé sur Core Location (premier plan et arrière-plan autorisé).
@MainActor
final class LocationService: NSObject, ObservableObject, LocationProviding {
    @Published private(set) var currentLocation: Location?
    @Published private(set) var isUpdating: Bool = false
    @Published private(set) var isBackgroundUpdatesActive: Bool = false
    @Published private(set) var isSignificantChangeMonitoringActive: Bool = false
    @Published private(set) var lastErrorMessage: String?
    @Published var precisionMode: LocationPrecisionMode {
        didSet {
            UserDefaults.standard.set(precisionMode.rawValue, forKey: Constants.Storage.locationPrecisionModeKey)
            applyPrecisionConfiguration()
        }
    }

    private let locationManager: CLLocationManager
    private let userId: String

    init(userId: String = Constants.App.localUserId) {
        self.userId = userId
        self.locationManager = CLLocationManager()
        if let saved = UserDefaults.standard.string(forKey: Constants.Storage.locationPrecisionModeKey),
           let mode = LocationPrecisionMode(rawValue: saved) {
            self.precisionMode = mode
        } else {
            self.precisionMode = .balanced
        }
        super.init()
        self.locationManager.delegate = self
        self.locationManager.activityType = .fitness
        applyPrecisionConfiguration()
    }

    func startUpdating() {
        let status = locationManager.authorizationStatus
        guard status == .authorizedWhenInUse || status == .authorizedAlways else {
            lastErrorMessage = "Permission GPS requise pour démarrer la localisation."
            isUpdating = false
            return
        }
        lastErrorMessage = nil
        applyPrecisionConfiguration()
        locationManager.startUpdatingLocation()
        isUpdating = true
        AppLogger.location.info("Suivi GPS démarré en mode \(self.precisionMode.rawValue, privacy: .public)")
    }

    func stopUpdating() {
        locationManager.stopUpdatingLocation()
        isUpdating = false
        setBackgroundUpdatesEnabled(false)
        AppLogger.location.info("Suivi GPS arrêté")
    }

    func requestSingleUpdate() {
        let status = locationManager.authorizationStatus
        guard status == .authorizedWhenInUse || status == .authorizedAlways else {
            lastErrorMessage = "Permission GPS non accordée."
            return
        }
        lastErrorMessage = nil
        locationManager.requestLocation()
    }

    /// Active ou désactive officiellement les mises à jour GPS en arrière-plan (nécessite UIBackgroundModes=location).
    func setBackgroundUpdatesEnabled(_ enabled: Bool) {
        let status = locationManager.authorizationStatus
        let canRunBackground = enabled && (status == .authorizedAlways || status == .authorizedWhenInUse)

        locationManager.allowsBackgroundLocationUpdates = canRunBackground
        locationManager.showsBackgroundLocationIndicator = canRunBackground
        locationManager.pausesLocationUpdatesAutomatically = !canRunBackground
        isBackgroundUpdatesActive = canRunBackground
    }

    func setSignificantChangeMonitoringEnabled(_ enabled: Bool) {
        guard CLLocationManager.significantLocationChangeMonitoringAvailable() else {
            isSignificantChangeMonitoringActive = false
            return
        }
        let status = locationManager.authorizationStatus
        if enabled && status == .authorizedAlways {
            locationManager.startMonitoringSignificantLocationChanges()
            isSignificantChangeMonitoringActive = true
        } else {
            locationManager.stopMonitoringSignificantLocationChanges()
            isSignificantChangeMonitoringActive = false
        }
    }

    private func applyPrecisionConfiguration() {
        locationManager.desiredAccuracy = precisionMode.clAccuracy
        locationManager.distanceFilter = precisionMode.distanceFilterMeters
    }

    private func handleLocationUpdate(_ clLocation: CLLocation) {
        guard clLocation.horizontalAccuracy >= 0 else {
            lastErrorMessage = "Signal GPS insuffisant (précision invalide)."
            return
        }
        let mapped = Location(from: clLocation, userId: userId, source: .gps)
        guard mapped.isValidCoordinate else {
            lastErrorMessage = "Coordonnées GPS ignorées car hors plage valide."
            return
        }
        currentLocation = mapped
        lastErrorMessage = nil
    }

    private func handleLocationFailure(_ message: String) {
        lastErrorMessage = message
        AppLogger.location.error("Erreur CoreLocation : \(message, privacy: .public)")
    }
}

extension LocationService: CLLocationManagerDelegate {
    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let latest = locations.last else { return }
        Task { @MainActor [weak self] in
            self?.handleLocationUpdate(latest)
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        let message = error.localizedDescription
        Task { @MainActor [weak self] in
            self?.handleLocationFailure("GPS indisponible : \(message)")
        }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor [weak self] in
            guard let self else { return }
            if status == .denied || status == .restricted {
                self.stopUpdating()
                self.setSignificantChangeMonitoringEnabled(false)
                self.lastErrorMessage = "Accès à la localisation refusé ou restreint."
            }
        }
    }
}
