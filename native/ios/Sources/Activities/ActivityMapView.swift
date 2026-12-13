import CoreLocation
import MapLibre
import SwiftUI
import UIKit

/// The live activity map: a thin `MLNMapView` wrapper that draws an
/// `ActivityMapModel`. Everything it shows is decided by the model.
struct ActivityMapView: UIViewRepresentable {
    let model: ActivityMapModel
    var config: MapConfig = .current

    func makeCoordinator() -> Coordinator { Coordinator(config: config) }

    func makeUIView(context: Context) -> MLNMapView {
        let mapView = MLNMapView(frame: .zero)
        mapView.backgroundColor = .secondarySystemBackground
        mapView.delegate = context.coordinator
        // A drag over the map scrolls the page; pinching still zooms.
        mapView.allowsScrolling = false
        mapView.allowsTilting = false
        mapView.allowsRotating = false
        mapView.compassView.compassVisibility = .hidden
        if let url = config.styleURL { mapView.styleURL = url }
        return mapView
    }

    func updateUIView(_ mapView: MLNMapView, context: Context) {
        context.coordinator.show(model, on: mapView)
    }

    final class Coordinator: NSObject, MLNMapViewDelegate {
        private let config: MapConfig
        private var model: ActivityMapModel?
        private var layers: ActivityMapLayers?
        private var framed = false

        init(config: MapConfig) {
            self.config = config
        }

        func show(_ model: ActivityMapModel, on mapView: MLNMapView) {
            self.model = model
            layers?.update(model)
            frame(mapView)
        }

        func mapView(_ mapView: MLNMapView, didFinishLoading style: MLNStyle) {
            guard let model else { return }
            layers = ActivityMapLayers(style: style, accent: config.accentColor, model: model)
            frame(mapView)
        }

        /// Once, after the style loads: the rider's own pans and zooms stick.
        private func frame(_ mapView: MLNMapView) {
            guard !framed, layers != nil, let model, mapView.bounds.width > 0 else { return }
            framed = true
            switch model.framing {
            case .none:
                break
            case .center(let latitude, let longitude):
                mapView.setCenter(CLLocationCoordinate2D(latitude: latitude, longitude: longitude), zoomLevel: 15, animated: false)
            case .box:
                if let bounds = ActivityMapLayers.bounds(model.framing) {
                    mapView.setVisibleCoordinateBounds(bounds, edgePadding: ActivityMapLayers.padding, animated: false, completionHandler: nil)
                }
            }
        }
    }
}

/// The sources and layers an activity map draws: the track (accent line on a
/// white casing), the highlighted range on top, and the scrub point. Declared
/// once as `specs`, which build both the live map's style layers and the
/// self-contained style `ActivityMapSnapshot` renders.
struct ActivityMapLayers {
    static let padding = UIEdgeInsets(top: 24, left: 24, bottom: 24, right: 24)

    enum Source: String, CaseIterable {
        case track = "activity-track"
        case highlight = "activity-highlight"
        case scrub = "activity-scrub"
    }

    enum Spec {
        case line(id: String, source: Source, color: UIColor, width: Double)
        case circle(id: String, source: Source, color: UIColor, radius: Double, stroke: UIColor, strokeWidth: Double)
    }

    static func specs(accent: UIColor) -> [Spec] {
        [
            .line(id: "activity-track-casing", source: .track, color: .white, width: 7),
            .line(id: "activity-track-line", source: .track, color: accent, width: 4),
            .line(id: "activity-highlight-line", source: .highlight, color: accent.darker, width: 6),
            .circle(id: "activity-scrub-point", source: .scrub, color: accent, radius: 6, stroke: .white, strokeWidth: 3),
        ]
    }

    /// GeoJSON for each source; an empty collection when there's nothing to draw.
    static func geoJSON(_ source: Source, _ model: ActivityMapModel) -> [String: Any] {
        let geometry: [String: Any]? = switch source {
        case .track: model.track.count >= 2 ? ActivityMapModel.lineString(model.track) : nil
        case .highlight: model.highlightedTrack.count >= 2 ? ActivityMapModel.lineString(model.highlightedTrack) : nil
        case .scrub: model.scrubPoint.map { ["type": "Point", "coordinates": [$0.longitude, $0.latitude]] }
        }
        let features = geometry.map { [["type": "Feature", "properties": [String: Any](), "geometry": $0]] } ?? []
        return ["type": "FeatureCollection", "features": features]
    }

    private let sources: [Source: MLNShapeSource]

    /// Adds the sources and layers to a live map's style.
    init(style: MLNStyle, accent: UIColor, model: ActivityMapModel) {
        var sources: [Source: MLNShapeSource] = [:]
        for source in Source.allCases {
            let shapeSource = MLNShapeSource(identifier: source.rawValue, shape: Self.shape(source, model), options: nil)
            style.addSource(shapeSource)
            sources[source] = shapeSource
        }
        self.sources = sources

        for spec in Self.specs(accent: accent) {
            switch spec {
            case let .line(id, source, color, width):
                let layer = MLNLineStyleLayer(identifier: id, source: sources[source]!)
                layer.lineColor = NSExpression(forConstantValue: color)
                layer.lineWidth = NSExpression(forConstantValue: width)
                layer.lineCap = NSExpression(forConstantValue: "round")
                layer.lineJoin = NSExpression(forConstantValue: "round")
                style.addLayer(layer)
            case let .circle(id, source, color, radius, stroke, strokeWidth):
                let layer = MLNCircleStyleLayer(identifier: id, source: sources[source]!)
                layer.circleColor = NSExpression(forConstantValue: color)
                layer.circleRadius = NSExpression(forConstantValue: radius)
                layer.circleStrokeColor = NSExpression(forConstantValue: stroke)
                layer.circleStrokeWidth = NSExpression(forConstantValue: strokeWidth)
                style.addLayer(layer)
            }
        }
    }

    func update(_ model: ActivityMapModel) {
        for (source, shapeSource) in sources {
            shapeSource.shape = Self.shape(source, model)
        }
    }

    /// `base` (a style JSON object) with the sources inlined and the layers on top.
    static func style(base: [String: Any], accent: UIColor, model: ActivityMapModel) -> [String: Any] {
        var style = base
        var sources = base["sources"] as? [String: Any] ?? [:]
        for source in Source.allCases {
            sources[source.rawValue] = ["type": "geojson", "data": geoJSON(source, model)]
        }
        style["sources"] = sources
        let layers = specs(accent: accent).map { spec -> [String: Any] in
            switch spec {
            case let .line(id, source, color, width):
                ["id": id, "type": "line", "source": source.rawValue,
                 "layout": ["line-cap": "round", "line-join": "round"],
                 "paint": ["line-color": color.cssRGBA, "line-width": width]]
            case let .circle(id, source, color, radius, stroke, strokeWidth):
                ["id": id, "type": "circle", "source": source.rawValue,
                 "paint": ["circle-color": color.cssRGBA, "circle-radius": radius,
                           "circle-stroke-color": stroke.cssRGBA, "circle-stroke-width": strokeWidth]]
            }
        }
        style["layers"] = (base["layers"] as? [Any] ?? []) + layers
        return style
    }

    static func bounds(_ framing: RouteFraming) -> MLNCoordinateBounds? {
        guard case let .box(minLat, minLon, maxLat, maxLon) = framing else { return nil }
        return MLNCoordinateBounds(
            sw: CLLocationCoordinate2D(latitude: minLat, longitude: minLon),
            ne: CLLocationCoordinate2D(latitude: maxLat, longitude: maxLon)
        )
    }

    private static func shape(_ source: Source, _ model: ActivityMapModel) -> MLNShape? {
        let data = try? JSONSerialization.data(withJSONObject: geoJSON(source, model))
        return data.flatMap { try? MLNShape(data: $0, encoding: String.Encoding.utf8.rawValue) }
    }
}

/// A still image of an activity map through `MLNMapSnapshotter`, drawing the
/// live map's layers on top of `base`. The live Metal view can't be
/// snapshotted, so this is how tests check real map pixels. The layers are
/// part of the style it loads: added once the style has loaded, they race the
/// render.
enum ActivityMapSnapshot {
    @MainActor
    static func render(_ model: ActivityMapModel, base: [String: Any], size: CGSize, accent: UIColor) async throws -> UIImage {
        let json = try JSONSerialization.data(withJSONObject: ActivityMapLayers.style(base: base, accent: accent, model: model))
        let url = FileManager.default.temporaryDirectory.appending(path: "activity-map-\(UUID().uuidString).json")
        try json.write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }

        let options = MLNMapSnapshotOptions(styleURL: url, camera: MLNMapCamera(), size: size)
        options.scale = 1
        switch model.framing {
        case .center(let latitude, let longitude):
            options.camera = MLNMapCamera(
                lookingAtCenter: CLLocationCoordinate2D(latitude: latitude, longitude: longitude),
                altitude: 1000, pitch: 0, heading: 0
            )
        case .box, .none:
            if let bounds = ActivityMapLayers.bounds(model.framing) {
                options.coordinateBounds = bounds.padded(by: 0.15)
            }
        }
        let snapshotter = MLNMapSnapshotter(options: options)
        return try await withCheckedThrowingContinuation { continuation in
            snapshotter.start { snapshot, error in
                if let image = snapshot?.image {
                    continuation.resume(returning: image)
                } else {
                    continuation.resume(throwing: error ?? CocoaError(.featureUnsupported))
                }
            }
        }
    }
}

private extension MLNCoordinateBounds {
    /// Grown on every side by `fraction` of its span, so the track doesn't touch the edges.
    func padded(by fraction: Double) -> MLNCoordinateBounds {
        let dLat = (ne.latitude - sw.latitude) * fraction
        let dLon = (ne.longitude - sw.longitude) * fraction
        return MLNCoordinateBounds(
            sw: CLLocationCoordinate2D(latitude: sw.latitude - dLat, longitude: sw.longitude - dLon),
            ne: CLLocationCoordinate2D(latitude: ne.latitude + dLat, longitude: ne.longitude + dLon)
        )
    }
}

private extension UIColor {
    var darker: UIColor {
        var hue: CGFloat = 0, saturation: CGFloat = 0, brightness: CGFloat = 0, alpha: CGFloat = 0
        getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: &alpha)
        return UIColor(hue: hue, saturation: saturation, brightness: brightness * 0.7, alpha: alpha)
    }

    var cssRGBA: String {
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
        getRed(&red, green: &green, blue: &blue, alpha: &alpha)
        return "rgba(\(Int((red * 255).rounded())), \(Int((green * 255).rounded())), \(Int((blue * 255).rounded())), \(alpha))"
    }
}
