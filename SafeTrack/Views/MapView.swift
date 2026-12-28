import MapKit
import SwiftUI

struct MapView: View {
    @ObservedObject var viewModel: MapViewModel

    var body: some View {
        NavigationStack {
            ZStack(alignment: .top) {
                Map(position: $viewModel.cameraPosition) {
                    if let location = viewModel.currentLocation, location.isValidCoordinate {
                        Marker("Ma position", coordinate: location.coordinate)
                            .tint(SafeTrackTheme.emergencyRed)

                        MapCircle(center: location.coordinate, radius: max(location.accuracy, 5))
                            .foregroundStyle(SafeTrackTheme.normalGreen.opacity(0.18))
                            .stroke(SafeTrackTheme.normalGreen.opacity(0.65), lineWidth: 1.5)
                    }
                }
                .mapStyle(.standard(elevation: .realistic))

                VStack(spacing: 12) {
                    topInfoBanner
                    Spacer()
                    bottomActionBar
                }
                .padding()
            }
            .navigationTitle("Localisation")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbarBackground(SafeTrackTheme.midnightBlue, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
        }
    }

    private var topInfoBanner: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            VStack(alignment: .leading, spacing: 6) {
                if let location = viewModel.currentLocation {
                    let freshness = location.freshness(relativeTo: context.date)
                    HStack {
                        Label(freshness.label, systemImage: "clock.fill")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(freshness == .stale ? SafeTrackTheme.emergencyRed : SafeTrackTheme.normalGreen)
                        Spacer()
                        Text("±\(Int(location.accuracy.rounded())) m")
                            .font(.subheadline.bold())
                            .foregroundStyle(.white)
                    }

                    HStack {
                        Text("Maj : \(location.timestamp.formatted(date: .omitted, time: .standard))")
                        Spacer()
                        Text("Âge : \(Int(location.ageSeconds(relativeTo: context.date))) s")
                    }
                    .font(.caption)
                    .foregroundStyle(SafeTrackTheme.secondaryText)
                } else {
                    Text(viewModel.errorMessage ?? "En attente d'une première position GPS valide.")
                        .font(.subheadline)
                        .foregroundStyle(.white)
                }
            }
            .padding(12)
            .background(SafeTrackTheme.midnightBlue.opacity(0.92))
            .overlay(
                RoundedRectangle(cornerRadius: 14)
                    .stroke(SafeTrackTheme.subtleBorder, lineWidth: 1)
            )
            .clipShape(RoundedRectangle(cornerRadius: 14))
        }
    }

    private var bottomActionBar: some View {
        HStack(spacing: 10) {
            Button {
                viewModel.centerOnCurrentLocation()
            } label: {
                Label("Centrer", systemImage: "location.fill")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(SafeTrackTheme.midnightBlue.opacity(0.94))
                    .foregroundStyle(.white)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
            }

            Button {
                viewModel.refreshPosition()
            } label: {
                Label("Actualiser", systemImage: "arrow.clockwise")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(SafeTrackTheme.deepSlate.opacity(0.94))
                    .foregroundStyle(.white)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
            }

            Button {
                viewModel.openDirectionsInAppleMaps()
            } label: {
                Label("Plans", systemImage: "arrow.triangle.turn.up.right.diamond.fill")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(SafeTrackTheme.normalGreen)
                    .foregroundStyle(.white)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
            }
            .disabled(viewModel.currentLocation == nil)
            .opacity(viewModel.currentLocation == nil ? 0.5 : 1)
        }
    }
}
