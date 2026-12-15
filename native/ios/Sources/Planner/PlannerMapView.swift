import CoreLocation
import MapLibre
import Observation
import SwiftUI
import UIKit

/// The live map's `PlannerProjection`. `tick` changes on every camera frame, so
/// SwiftUI views that place themselves through it re-place as the map moves.
@Observable
final class MapProjection: PlannerProjection {
    private(set) var tick = 0
    @ObservationIgnored weak var mapView: MLNMapView?

    func cameraMoved() {
        tick &+= 1
    }

    func point(for coordinate: LngLat) -> CGPoint {
        _ = tick
        guard let mapView else { return .zero }
        return mapView.convert(coordinate.location, toPointTo: mapView)
    }

    func coordinate(at point: CGPoint) -> LngLat {
        guard let mapView else { return LngLat(lng: 0, lat: 0) }
        let location = mapView.convert(point, toCoordinateFrom: mapView)
        return LngLat(lng: location.longitude, lat: location.latitude)
    }
}

extension LngLat {
    var location: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: lat, longitude: lng)
    }
}

/// The full-screen planner map: draws the routed line and the drag rubber band,
/// and turns long presses and taps into model edits. Handles are SwiftUI views
/// on top (`PlannerScreen`), not map annotations, so they drag at once.
struct PlannerMapView: UIViewRepresentable {
    let model: PlannerModel
    let projection: MapProjection
    var config: MapConfig = .current

    func makeCoordinator() -> Coordinator {
        Coordinator(model: model, projection: projection, accent: config.accentColor)
    }

    func makeUIView(context: Context) -> MLNMapView {
        let mapView = MLNMapView(frame: .zero)
        mapView.backgroundColor = .secondarySystemBackground
        mapView.delegate = context.coordinator
        mapView.allowsTilting = false
        mapView.compassView.compassVisibility = .hidden
        mapView.showsUserLocation = true
        if let url = config.styleURL { mapView.styleURL = url }
        mapView.setCenter(CLLocationCoordinate2D(latitude: 48.8566, longitude: 2.3522), zoomLevel: 11, animated: false)
        context.coordinator.attach(to: mapView)
        projection.mapView = mapView
        return mapView
    }

    func updateUIView(_ mapView: MLNMapView, context: Context) {}

    final class Coordinator: NSObject, MLNMapViewDelegate, UIGestureRecognizerDelegate {
        private let model: PlannerModel
        private let projection: MapProjection
        private let accent: UIColor
        private weak var mapView: MLNMapView?
        private var routeSource: MLNShapeSource?
        private var bandSource: MLNShapeSource?
        private var centeredOnUser = false
        private var framedRequest = 0

        init(model: PlannerModel, projection: MapProjection, accent: UIColor) {
            self.model = model
            self.projection = projection
            self.accent = accent
        }

        func attach(to mapView: MLNMapView) {
            self.mapView = mapView
            let longPress = UILongPressGestureRecognizer(target: self, action: #selector(longPressed(_:)))
            longPress.delegate = self
            mapView.addGestureRecognizer(longPress)
            let tap = UITapGestureRecognizer(target: self, action: #selector(tapped(_:)))
            tap.delegate = self
            mapView.addGestureRecognizer(tap)
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
            true
        }

        @MainActor @objc private func longPressed(_ recognizer: UILongPressGestureRecognizer) {
            guard recognizer.state == .began, let mapView else { return }
            if model.longPress(at: recognizer.location(in: mapView), projection: projection) {
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            }
        }

        @MainActor @objc private func tapped(_ recognizer: UITapGestureRecognizer) {
            guard let mapView else { return }
            if model.tapMap(at: recognizer.location(in: mapView), projection: projection) {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
            }
        }

        // MARK: Model → map

        @MainActor private func observe() {
            withObservationTracking {
                draw()
            } onChange: { [weak self] in
                DispatchQueue.main.async { self?.observe() }
            }
        }

        @MainActor private func draw() {
            routeSource?.shape = polyline(model.route)
            bandSource?.shape = model.rubberBand.flatMap(polyline)
            if model.framingRequest != framedRequest {
                framedRequest = model.framingRequest
                frame(model.route.isEmpty ? model.waypoints : model.route)
            }
        }

        /// Clear of the controls above and the sheet's peek below.
        @MainActor private func frame(_ coordinates: [LngLat]) {
            guard let mapView, coordinates.count >= 2 else { return }
            centeredOnUser = true
            var locations = coordinates.map(\.location)
            let padding = UIEdgeInsets(top: 120, left: 48, bottom: PlannerDetent.peekHeight + 72, right: 48)
            mapView.setVisibleCoordinates(&locations, count: UInt(locations.count), edgePadding: padding, animated: false)
        }

        private func polyline(_ coordinates: [LngLat]) -> MLNPolylineFeature? {
            guard coordinates.count >= 2 else { return nil }
            var locations = coordinates.map(\.location)
            return MLNPolylineFeature(coordinates: &locations, count: UInt(locations.count))
        }

        // MARK: MLNMapViewDelegate

        func mapView(_ mapView: MLNMapView, didFinishLoading style: MLNStyle) {
            let route = MLNShapeSource(identifier: "planner-route", shape: nil, options: nil)
            style.addSource(route)
            style.addLayer(line("planner-route-casing", route, color: .white, width: 9))
            style.addLayer(line("planner-route-line", route, color: accent, width: 5))
            routeSource = route

            let band = MLNShapeSource(identifier: "planner-band", shape: nil, options: nil)
            style.addSource(band)
            let bandLine = line("planner-band-line", band, color: accent, width: 3)
            bandLine.lineDashPattern = NSExpression(forConstantValue: [2, 1.5])
            style.addLayer(bandLine)
            bandSource = band

            MainActor.assumeIsolated { observe() }
        }

        private func line(_ id: String, _ source: MLNSource, color: UIColor, width: Double) -> MLNLineStyleLayer {
            let layer = MLNLineStyleLayer(identifier: id, source: source)
            layer.lineColor = NSExpression(forConstantValue: color)
            layer.lineWidth = NSExpression(forConstantValue: width)
            layer.lineCap = NSExpression(forConstantValue: "round")
            layer.lineJoin = NSExpression(forConstantValue: "round")
            return layer
        }

        /// Opens on the rider, once, if nothing is planned yet.
        func mapView(_ mapView: MLNMapView, didUpdate userLocation: MLNUserLocation?) {
            MainActor.assumeIsolated {
                guard !centeredOnUser, model.waypoints.isEmpty, let location = userLocation?.location?.coordinate else { return }
                centeredOnUser = true
                mapView.setCenter(location, zoomLevel: 13, animated: false)
            }
        }

        func mapViewRegionIsChanging(_ mapView: MLNMapView) { projection.cameraMoved() }
        func mapView(_ mapView: MLNMapView, regionDidChangeAnimated animated: Bool) { projection.cameraMoved() }
        func mapViewDidFinishRenderingFrame(_ mapView: MLNMapView, fullyRendered: Bool) { projection.cameraMoved() }
    }
}
