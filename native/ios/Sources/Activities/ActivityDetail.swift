import CoreLocation
import Foundation
import Observation

/// `GET /activities/:id.json`, the fields the detail screen reads so far (SI units,
/// see docs/native-json-api.md).
struct ActivityDetail: Decodable, Equatable, Sendable {
    struct Gear: Decodable, Equatable, Sendable {
        let id: Int
        let name: String
        let kind: String
    }

    /// A GeoJSON LineString.
    struct Track: Decodable, Equatable, Sendable {
        /// `[lng, lat]` pairs.
        let coordinates: [[Double]]
    }

    let id: Int
    let name: String
    let sport: String
    let sportCategory: String
    let startTime: Date
    let location: String?
    /// Metres.
    let distance: Double?
    /// Seconds.
    let movingTime: Int
    /// Metres.
    let totalElevationGain: Double?
    /// Metres per second.
    let avgSpeed: Double?
    let maxSpeed: Double?
    let avgHeartRate: Int?
    let maxHeartRate: Int?
    /// Watts.
    let avgPower: Int?
    let normalizedPower: Int?
    let maxPower: Int?
    let avgCadence: Int?
    let description: String?
    let gear: Gear?
    let track: Track?

    static func decode(_ data: Data) throws -> ActivityDetail {
        try JSONDecoder.api.decode(ActivityDetail.self, from: data)
    }
}

/// `GET /activities/:id/streams.json`: aligned series, index `i` of each is the same moment.
struct ActivityStreams: Decodable, Equatable, Sendable {
    let elapsedS: [Int]
    /// Metres from the start.
    let distance: [Double?]
    /// `[lng, lat]`, or `nil` where the point has no position.
    let coordinate: [[Double]?]
    /// Metres.
    let altitude: [Double?]
    let speed: [Double?]
    let cadence: [Double?]
    let power: [Double?]
    let heartRate: [Int?]

    static func decode(_ data: Data) throws -> ActivityStreams {
        try JSONDecoder.api.decode(ActivityStreams.self, from: data)
    }
}

private extension JSONDecoder {
    static var api: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}

protocol ActivityDetailFetching: Sendable {
    func activity(_ id: Int) async throws -> ActivityDetail
    func streams(_ id: Int) async throws -> ActivityStreams
}

extension APIClient: ActivityDetailFetching {
    func activity(_ id: Int) async throws -> ActivityDetail {
        try ActivityDetail.decode(await okData("activities/\(id).json"))
    }

    func streams(_ id: Int) async throws -> ActivityStreams {
        try ActivityStreams.decode(await okData("activities/\(id)/streams.json"))
    }

    private func okData(_ path: String) async throws -> Data {
        let (data, response) = try await data(for: request(path))
        guard response.statusCode == 200 else { throw HTTPStatusError(status: response.statusCode) }
        return data
    }
}

/// The activity detail screen model. `show` and `streams` load together; the
/// screen shows once both are in.
@MainActor
@Observable
final class ActivityDetailModel {
    enum Phase: Equatable {
        case loading
        case content
        case error
    }

    let activityID: Int
    private(set) var phase: Phase = .loading
    private(set) var detail: ActivityDetail?
    private(set) var streams: ActivityStreams?
    private(set) var map: ActivityMapModel?

    @ObservationIgnored private let api: ActivityDetailFetching
    @ObservationIgnored private let router: NativeRouter
    @ObservationIgnored private var loadTask: Task<Void, Never>?

    init(activityID: Int, api: ActivityDetailFetching, router: NativeRouter) {
        self.activityID = activityID
        self.api = api
        self.router = router
    }

    /// Loads unless already loaded or loading.
    func appeared() {
        guard detail == nil else { return }
        load()
    }

    func retry() {
        load()
    }

    func gearTapped() {
        guard let gear = detail?.gear else { return }
        router.route("/gears/\(gear.id)")
    }

    /// Waits for the load in flight. For tests.
    func settle() async {
        await loadTask?.value
    }

    private func load() {
        guard loadTask == nil else { return }
        phase = .loading
        let id = activityID
        let api = api
        loadTask = Task {
            do {
                async let detail = api.activity(id)
                async let streams = api.streams(id)
                let (loaded, series) = try await (detail, streams)
                self.detail = loaded
                self.streams = series
                map = ActivityMapModel(track: loaded.track, streams: series)
                phase = .content
            } catch {
                phase = .error
            }
            loadTask = nil
        }
    }
}

/// What the map draws, kept apart from `MLNMapView` so screens and tests can
/// swap the real map for a placeholder. Scrubbing and highlighting index into
/// the streams, so a chart and an effort row can drive them.
struct ActivityMapModel {
    let track: [CLLocationCoordinate2D]
    let framing: RouteFraming
    /// Per stream index, `nil` where the point has no position.
    private let streamCoordinates: [CLLocationCoordinate2D?]
    private(set) var scrubIndex: Int?
    private(set) var highlightedRange: ClosedRange<Int>?

    /// `nil` without GPS: the web shows no map then either.
    init?(track: ActivityDetail.Track?, streams: ActivityStreams?) {
        let coordinates = track?.coordinates.compactMap(Self.coordinate) ?? []
        guard coordinates.count >= 2 else { return nil }
        self.track = coordinates
        framing = RouteBounds.framing(for: coordinates)
        streamCoordinates = streams?.coordinate.map { $0.flatMap(Self.coordinate) } ?? []
    }

    /// Where the scrubbed moment was, if it has a position.
    var scrubPoint: CLLocationCoordinate2D? {
        scrubIndex.flatMap { streamCoordinates.indices.contains($0) ? streamCoordinates[$0] : nil }
    }

    /// The positioned points of the highlighted range, in order.
    var highlightedTrack: [CLLocationCoordinate2D] {
        guard let range = highlightedRange else { return [] }
        let lower = max(range.lowerBound, 0)
        let upper = min(range.upperBound, streamCoordinates.count - 1)
        guard lower <= upper else { return [] }
        return streamCoordinates[lower...upper].compactMap { $0 }
    }

    mutating func scrub(to index: Int?) {
        scrubIndex = index
    }

    mutating func highlight(_ range: ClosedRange<Int>?) {
        highlightedRange = range
    }

    /// The GeoJSON LineString the map layers draw.
    static func lineString(_ coordinates: [CLLocationCoordinate2D]) -> [String: Any] {
        ["type": "LineString", "coordinates": coordinates.map { [$0.longitude, $0.latitude] }]
    }

    private static func coordinate(_ pair: [Double]) -> CLLocationCoordinate2D? {
        guard pair.count >= 2 else { return nil }
        return CLLocationCoordinate2D(latitude: pair[1], longitude: pair[0])
    }
}

/// One elevation profile sample: altitude against distance from the start.
struct ElevationSample: Equatable {
    /// Index into the streams, for scrubbing.
    let index: Int
    /// Kilometres.
    let distance: Double
    /// Metres.
    let altitude: Double
}

/// One tile of the summary metrics grid.
struct SummaryMetric: Equatable, Identifiable {
    let label: String
    let value: String
    let symbol: String
    var id: String { label }
}

/// The detail screen's sections, formatted from SI units. Show/hide rules
/// follow the web's `activities/_activity` partial.
enum ActivityDetailFormat {
    /// `samedi 10 janvier 2026 à 09:00 · Paris`.
    static func subtitle(_ activity: ActivityDetail, timeZone: TimeZone = .current) -> String {
        let formatter = DateFormatter()
        formatter.locale = french
        formatter.timeZone = timeZone
        formatter.dateFormat = "EEEE d MMMM yyyy 'à' HH:mm"
        return [formatter.string(from: activity.startTime), activity.location?.trimmingCharacters(in: .whitespaces)]
            .compactMap { $0?.isEmpty == false ? $0 : nil }
            .joined(separator: " · ")
    }

    /// The summary grid, in the web's order: distance, moving time, climbing,
    /// pace or speed, then heart rate, power and cadence when recorded.
    static func metrics(_ activity: ActivityDetail) -> [SummaryMetric] {
        let usesPace = activity.sportCategory == "running"
        var metrics: [SummaryMetric] = []
        func add(_ label: String, _ value: String?, _ symbol: String) {
            if let value { metrics.append(SummaryMetric(label: label, value: value, symbol: symbol)) }
        }

        add("Distance", ActivityFormat.distance(activity.distance), "ruler")
        add("Durée de déplacement", ActivityFormat.duration(activity.movingTime), "clock")
        add("Dénivelé positif", activity.totalElevationGain.map { "\(Int($0)) m" }, "mountain.2")
        if usesPace {
            add("Allure moyenne", pace(distance: activity.distance, seconds: activity.movingTime), "gauge.with.needle")
        } else {
            add("Vitesse moyenne", speed(activity.avgSpeed), "gauge.with.needle")
        }
        add("Vitesse max", speed(activity.maxSpeed), "gauge.with.needle")
        add("FC moyenne", activity.avgHeartRate.map { "\($0) bpm" }, "heart")
        add("FC max", activity.maxHeartRate.map { "\($0) bpm" }, "heart")
        add("Puissance moyenne", activity.avgPower.map { "\($0) W" }, "bolt")
        add("Puissance pondérée", activity.normalizedPower.map { "\($0) W" }, "bolt")
        add("Puissance max", activity.maxPower.map { "\($0) W" }, "bolt")
        add("Cadence moyenne", activity.avgCadence.map { "\($0) \(usesPace ? "spm" : "rpm")" }, "metronome")
        return metrics
    }

    /// `32,4 km/h` from metres per second.
    static func speed(_ metersPerSecond: Double?) -> String? {
        guard let metersPerSecond else { return nil }
        return (metersPerSecond * 3.6).formatted(.number.precision(.fractionLength(1)).locale(french)) + " km/h"
    }

    /// `5:12 /km`; `nil` without a distance.
    static func pace(distance: Double?, seconds: Int) -> String? {
        guard let distance, distance > 0, seconds > 0 else { return nil }
        let perKm = Int((Double(seconds) / (distance / 1000)).rounded())
        return String(format: "%d:%02d /km", perKm / 60, perKm % 60)
    }

    /// Altitude against distance, skipping points with either missing; `nil`
    /// when there's nothing to draw, as the web hides the profile then.
    static func elevationProfile(_ streams: ActivityStreams?) -> [ElevationSample]? {
        guard let streams else { return nil }
        let samples = streams.altitude.indices.compactMap { index -> ElevationSample? in
            guard let altitude = streams.altitude[index],
                  streams.distance.indices.contains(index),
                  let distance = streams.distance[index] else { return nil }
            return ElevationSample(index: index, distance: distance / 1000, altitude: altitude)
        }
        return samples.count >= 2 ? samples : nil
    }

    static func gearSymbol(_ kind: String) -> String {
        kind == "shoes" ? "shoeprints.fill" : "bicycle"
    }

    private static let french = Locale(identifier: "fr_FR")
}

/// Which `/activities/:id` URLs open the native detail. Debug builds only: the
/// served path configuration doesn't route there until every section has
/// landed on both platforms (#39).
enum NativeActivityDetailSwitch {
    /// The launch argument / user default that turns the screen on.
    static let defaultsKey = "nativeActivityDetail"

    static func activityID(for url: URL, enabled: Bool) -> Int? {
        guard enabled else { return nil }
        let parts = url.pathComponents.filter { $0 != "/" }
        guard parts.count == 2, parts[0] == "activities", url.pathExtension.isEmpty else { return nil }
        return Int(parts[1])
    }
}
