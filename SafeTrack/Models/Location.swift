import CoreLocation
import Foundation

/// Source d'acquisition de la position géographique.
enum LocationSource: String, Codable, Equatable, Sendable {
    case gps = "gps"
    case cachedLocal = "cached_local"
    case externalBLE = "external_ble"
}

/// Niveau de fraîcheur d'une position afin de ne jamais présenter une position ancienne comme actuelle.
enum LocationFreshness: Equatable, Sendable {
    case live        // < 60 secondes
    case recent      // 1 à 5 minutes
    case stale       // > 5 minutes

    var label: String {
        switch self {
        case .live: return "Position récente"
        case .recent: return "Position datant de quelques minutes"
        case .stale: return "Position ancienne (non actuelle)"
        }
    }
}

/// Qualité de précision horizontale GPS.
enum LocationAccuracyQuality: Equatable, Sendable {
    case high        // <= 15 m
    case moderate    // <= 50 m
    case low         // > 50 m
    case invalid     // < 0

    var label: String {
        switch self {
        case .high: return "Bonne précision"
        case .moderate: return "Précision moyenne"
        case .low: return "Précision faible"
        case .invalid: return "Signal invalide"
        }
    }
}

/// Coordonnée géographique horodatée (alignée avec la collection Firestore `locations`).
struct Location: Identifiable, Codable, Equatable, Sendable {
    var id: String { locationId }
    let locationId: String
    let userId: String
    let latitude: Double
    let longitude: Double
    let accuracy: Double
    let altitude: Double?
    let speed: Double?
    let course: Double?
    let timestamp: Date
    let source: LocationSource

    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }

    var isValidCoordinate: Bool {
        Validators.isValidCoordinate(latitude: latitude, longitude: longitude) && accuracy >= 0
    }

    func ageSeconds(relativeTo now: Date = Date()) -> TimeInterval {
        max(0, now.timeIntervalSince(timestamp))
    }

    func freshness(relativeTo now: Date = Date()) -> LocationFreshness {
        let age = ageSeconds(relativeTo: now)
        if age < Constants.Location.liveThresholdSeconds {
            return .live
        } else if age < Constants.Location.staleThresholdSeconds {
            return .recent
        } else {
            return .stale
        }
    }

    var accuracyQuality: LocationAccuracyQuality {
        if accuracy < 0 { return .invalid }
        if accuracy <= Constants.Location.highAccuracyMeters { return .high }
        if accuracy <= Constants.Location.moderateAccuracyMeters { return .moderate }
        return .low
    }

    init(
        locationId: String = UUID().uuidString,
        userId: String,
        latitude: Double,
        longitude: Double,
        accuracy: Double,
        altitude: Double? = nil,
        speed: Double? = nil,
        course: Double? = nil,
        timestamp: Date = Date(),
        source: LocationSource = .gps
    ) {
        self.locationId = locationId
        self.userId = userId
        self.latitude = latitude
        self.longitude = longitude
        self.accuracy = accuracy
        self.altitude = altitude
        self.speed = speed
        self.course = course
        self.timestamp = timestamp
        self.source = source
    }

    init(from clLocation: CLLocation, userId: String, source: LocationSource = .gps) {
        self.init(
            userId: userId,
            latitude: clLocation.coordinate.latitude,
            longitude: clLocation.coordinate.longitude,
            accuracy: clLocation.horizontalAccuracy,
            altitude: clLocation.verticalAccuracy >= 0 ? clLocation.altitude : nil,
            speed: clLocation.speed >= 0 ? clLocation.speed : nil,
            course: clLocation.course >= 0 ? clLocation.course : nil,
            timestamp: clLocation.timestamp,
            source: source
        )
    }
}
