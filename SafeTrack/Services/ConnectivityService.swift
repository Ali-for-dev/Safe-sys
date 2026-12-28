import Foundation
import Network
import UIKit

private final class ObserverBag: @unchecked Sendable {
    var tokens: [NSObjectProtocol] = []
    deinit {
        for token in tokens {
            NotificationCenter.default.removeObserver(token)
        }
    }
}

/// Surveille la connectivité réseau réelle (NWPathMonitor) et l'état de la batterie iPhone.
@MainActor
final class ConnectivityService: ObservableObject {
    @Published private(set) var connectivityStatus: ConnectivityStatus = .offline
    @Published private(set) var interfaceDescription: String = "Inconnue"
    @Published private(set) var batteryLevel: Double = -1
    @Published private(set) var isLowPowerModeEnabled: Bool = false

    private let monitor = NWPathMonitor()
    private let monitorQueue = DispatchQueue(label: "com.safetrack.network.monitor")
    private let observerBag = ObserverBag()

    init() {
        startNetworkMonitoring()
        startBatteryMonitoring()
    }

    deinit {
        monitor.cancel()
    }

    func snapshotDevice(userId: String) -> Device {
        Device(
            deviceId: UIDevice.current.identifierForVendor?.uuidString ?? "iphone-local",
            userId: userId,
            batteryLevel: batteryLevel,
            isLowPowerModeEnabled: isLowPowerModeEnabled,
            connectivityStatus: connectivityStatus,
            lastUpdate: Date(),
            deviceType: .iPhone
        )
    }

    private func startNetworkMonitoring() {
        monitor.pathUpdateHandler = { [weak self] path in
            let status: ConnectivityStatus
            if path.status == .satisfied {
                status = path.isConstrained ? .constrained : .online
            } else {
                status = .offline
            }

            let iface: String
            if path.usesInterfaceType(.wifi) {
                iface = "Wi-Fi"
            } else if path.usesInterfaceType(.cellular) {
                iface = "Réseau cellulaire"
            } else if path.usesInterfaceType(.wiredEthernet) {
                iface = "Ethernet"
            } else {
                iface = "Aucun réseau"
            }

            Task { @MainActor [weak self] in
                self?.connectivityStatus = status
                self?.interfaceDescription = iface
            }
        }
        monitor.start(queue: monitorQueue)
    }

    private func startBatteryMonitoring() {
        UIDevice.current.isBatteryMonitoringEnabled = true
        refreshBatteryState()

        let center = NotificationCenter.default
        let levelObserver = center.addObserver(
            forName: UIDevice.batteryLevelDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refreshBatteryState()
            }
        }
        let lowPowerObserver = center.addObserver(
            forName: Notification.Name.NSProcessInfoPowerStateDidChange,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.refreshBatteryState()
            }
        }
        observerBag.tokens = [levelObserver, lowPowerObserver]
    }

    private func refreshBatteryState() {
        let level = Double(UIDevice.current.batteryLevel)
        batteryLevel = level >= 0 ? level : -1
        isLowPowerModeEnabled = ProcessInfo.processInfo.isLowPowerModeEnabled
    }
}
