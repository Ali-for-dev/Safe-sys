import Combine
import Foundation
import MapKit
import SwiftUI

@MainActor
final class MapViewModel: ObservableObject {
    @Published var cameraPosition: MapCameraPosition = .automatic
    @Published private(set) var currentLocation: Location?
    @Published private(set) var permissionState: LocationPermissionState = .notDetermined
    @Published private(set) var errorMessage: String?

    private let locationService: LocationService
    private let permissionManager: PermissionManager
    private var cancellables = Set<AnyCancellable>()
    private var hasCenteredOnce = false

    init(locationService: LocationService, permissionManager: PermissionManager) {
        self.locationService = locationService
        self.permissionManager = permissionManager

        permissionManager.$locationPermission
            .assign(to: &$permissionState)

        locationService.$lastErrorMessage
            .assign(to: &$errorMessage)

        locationService.$currentLocation
            .sink { [weak self] location in
                guard let self else { return }
                self.currentLocation = location
                if let location, !self.hasCenteredOnce {
                    self.hasCenteredOnce = true
                    self.centerOn(location: location)
                }
            }
            .store(in: &cancellables)
    }

    func centerOnCurrentLocation() {
        guard let currentLocation else {
            locationService.requestSingleUpdate()
            return
        }
        centerOn(location: currentLocation)
    }

    func refreshPosition() {
        if permissionState.isAuthorized {
            locationService.requestSingleUpdate()
        } else if permissionState == .notDetermined {
            permissionManager.requestWhenInUseLocation()
        } else {
            permissionManager.openAppSettings()
        }
    }

    func openDirectionsInAppleMaps() {
        guard let currentLocation, currentLocation.isValidCoordinate else { return }
        let placemark = MKPlacemark(coordinate: currentLocation.coordinate)
        let mapItem = MKMapItem(placemark: placemark)
        mapItem.name = "Dernière position SafeTrack"
        mapItem.openInMaps(launchOptions: [
            MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeDriving
        ])
    }

    private func centerOn(location: Location) {
        let region = MKCoordinateRegion(
            center: location.coordinate,
            span: MKCoordinateSpan(
                latitudeDelta: Constants.Location.defaultMapSpanDelta,
                longitudeDelta: Constants.Location.defaultMapSpanDelta
            )
        )
        cameraPosition = .region(region)
    }
}
