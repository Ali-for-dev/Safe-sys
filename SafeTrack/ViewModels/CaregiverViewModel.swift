import Combine
import Foundation
import MapKit
import SwiftUI

@MainActor
final class CaregiverViewModel: ObservableObject {
    @Published private(set) var monitoredProfiles: [User] = []
    @Published var selectedUserId: String? {
        didSet {
            if oldValue != selectedUserId {
                startObservingSelectedPerson()
            }
        }
    }

    @Published private(set) var latestLocation: Location?
    @Published private(set) var emergencies: [Emergency] = []
    @Published private(set) var latestDevice: Device?
    @Published var cameraPosition: MapCameraPosition = .automatic
    @Published private(set) var actionMessage: String?
    @Published private(set) var isAcknowledging = false

    private let firebaseService: FirebaseService
    private var cancellables = Set<AnyCancellable>()

    var selectedProfile: User? {
        monitoredProfiles.first { $0.userId == selectedUserId }
    }

    var latestOpenEmergency: Emergency? {
        emergencies.first {
            $0.status == .dispatchedPendingAck ||
            $0.status == .pendingConfirmation ||
            $0.status == .savedLocallyOffline
        }
    }

    init(firebaseService: FirebaseService) {
        self.firebaseService = firebaseService

        firebaseService.$monitoredProfiles
            .sink { [weak self] profiles in
                guard let self else { return }
                self.monitoredProfiles = profiles
                if self.selectedUserId == nil || !profiles.contains(where: { $0.userId == self.selectedUserId }) {
                    self.selectedUserId = profiles.first?.userId
                }
            }
            .store(in: &cancellables)
    }

    func acknowledgeEmergency(_ emergency: Emergency) {
        isAcknowledging = true
        actionMessage = nil
        Task {
            do {
                try await firebaseService.acknowledgeEmergency(eventId: emergency.eventId)
                actionMessage = "Accusé de réception envoyé."
            } catch {
                actionMessage = "Impossible de confirmer : \(error.localizedDescription)"
            }
            isAcknowledging = false
        }
    }

    func openDirectionsInAppleMaps() {
        guard let latestLocation, latestLocation.isValidCoordinate else { return }
        let placemark = MKPlacemark(coordinate: latestLocation.coordinate)
        let item = MKMapItem(placemark: placemark)
        item.name = selectedProfile?.displayName ?? "Personne surveillée"
        item.openInMaps(launchOptions: [
            MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeDriving
        ])
    }

    private func startObservingSelectedPerson() {
        latestLocation = nil
        emergencies = []
        latestDevice = nil

        guard let selectedUserId else { return }
        firebaseService.observeMonitoredPerson(
            userId: selectedUserId,
            onLocation: { [weak self] location in
                self?.latestLocation = location
                if let location, location.isValidCoordinate {
                    self?.cameraPosition = .region(
                        MKCoordinateRegion(
                            center: location.coordinate,
                            span: MKCoordinateSpan(
                                latitudeDelta: Constants.Location.defaultMapSpanDelta,
                                longitudeDelta: Constants.Location.defaultMapSpanDelta
                            )
                        )
                    )
                }
            },
            onEmergencies: { [weak self] items in
                self?.emergencies = items
            },
            onDevice: { [weak self] device in
                self?.latestDevice = device
            }
        )
    }
}
