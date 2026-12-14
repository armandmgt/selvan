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

    struct EffortScore: Decodable, Equatable, Sendable {
        let value: Double
        /// How it compares with the rider's recent outings; `nil` without enough history.
        let band: String?
        /// `heart_rate` or `power`.
        let source: String
    }

    struct HeartRateZone: Decodable, Equatable, Sendable {
        let zone: Int
        let minBpm: Int
        /// `nil` for the top zone.
        let maxBpm: Int?
        let seconds: Int
        let percent: Int
    }

    struct PowerZone: Decodable, Equatable, Sendable {
        let zone: Int
        let minWatts: Int
        /// `nil` for the top zone.
        let maxWatts: Int?
        let seconds: Int
        let percent: Int
    }

    struct BestEffort: Decodable, Equatable, Sendable, RangedEffort {
        let id: Int
        /// `10k`, `power_5m`, … (`best_effort.distance.*` on the web).
        let key: String
        /// `distance` or `power`.
        let kind: String
        /// `nil` for a power effort.
        let meters: Double?
        let elapsedSeconds: Double
        /// Watts, power efforts only.
        let averagePower: Double?
        var rank: Int?
        var removed: Bool
        let startS: Int?
        let endS: Int?

        var isPower: Bool { kind == "power" }
    }

    struct SegmentEffort: Decodable, Equatable, Sendable, RangedEffort {
        let id: Int
        let segmentId: Int
        let name: String
        let elapsedSeconds: Double
        let rank: Int?
        /// Counts for the rider's own PRs, never on the leaderboard.
        let isPrivate: Bool
        let startS: Int?
        let endS: Int?

        private enum CodingKeys: String, CodingKey {
            case id, segmentId, name, elapsedSeconds, rank, startS, endS
            case isPrivate = "private"
        }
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
    var visibility: ActivityVisibility
    /// The signed share link; `nil` while private. Kept a string: the server's
    /// golden files carry a `<signature>` placeholder that isn't a valid URL.
    var shareUrl: String?
    let gear: Gear?
    let effortScore: EffortScore?
    /// `nil` until the rider sets a max HR, or without heart-rate data.
    let heartRateZones: [HeartRateZone]?
    /// `nil` until the rider sets an FTP, or without power data.
    let powerZones: [PowerZone]?
    var bestEfforts: [BestEffort]
    let segmentEfforts: [SegmentEffort]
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

/// Who sees an activity: `visibility` in the JSON.
enum ActivityVisibility: String, CaseIterable, Identifiable, Decodable, Sendable {
    case `private`
    case shareable
    case `public`

    var id: String { rawValue }

    var label: String {
        switch self {
        case .private: "Privée"
        case .shareable: "Partageable"
        case .public: "Publique"
        }
    }
}

/// A best effort or segment effort: a stretch of the activity, in elapsed seconds.
protocol RangedEffort {
    var startS: Int? { get }
    var endS: Int? { get }
}

/// `PATCH /best_efforts/:id.json`.
struct BestEffortUpdate: Decodable, Equatable, Sendable {
    let id: Int
    let rank: Int?
    let removed: Bool

    init(id: Int, rank: Int?, removed: Bool) {
        self.id = id
        self.rank = rank
        self.removed = removed
    }

    private enum CodingKeys: String, CodingKey {
        case id, rank, removedAt
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(Int.self, forKey: .id)
        rank = try container.decodeIfPresent(Int.self, forKey: .rank)
        removed = try container.decodeIfPresent(String.self, forKey: .removedAt) != nil
    }

    static func decode(_ data: Data) throws -> BestEffortUpdate {
        try JSONDecoder.api.decode(BestEffortUpdate.self, from: data)
    }
}

/// The fields of `PATCH /activities/:id.json` the detail screen reads back.
struct ActivityUpdate: Decodable, Equatable, Sendable {
    let visibility: ActivityVisibility
    let shareUrl: String?

    static func decode(_ data: Data) throws -> ActivityUpdate {
        try JSONDecoder.api.decode(ActivityUpdate.self, from: data)
    }
}

/// A non-2xx answer, with the error envelope's ready-to-show French `message`
/// when the server sent one (docs/native-json-api.md).
struct APIRequestError: Error, Equatable {
    let status: Int
    let message: String?

    static func message(from data: Data) -> String? {
        struct Envelope: Decodable {
            struct Body: Decodable { let message: String? }
            let error: Body
        }
        return (try? JSONDecoder().decode(Envelope.self, from: data))?.error.message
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

protocol ActivityDetailAPI: Sendable {
    func activity(_ id: Int) async throws -> ActivityDetail
    func streams(_ id: Int) async throws -> ActivityStreams
    func setBestEffortRemoved(_ id: Int, removed: Bool) async throws -> BestEffortUpdate
    func updateVisibility(_ id: Int, to visibility: ActivityVisibility) async throws -> ActivityUpdate
    func deleteActivity(_ id: Int) async throws
}

extension APIClient: ActivityDetailAPI {
    func activity(_ id: Int) async throws -> ActivityDetail {
        try ActivityDetail.decode(await okData("activities/\(id).json"))
    }

    func streams(_ id: Int) async throws -> ActivityStreams {
        try ActivityStreams.decode(await okData("activities/\(id)/streams.json"))
    }

    func setBestEffortRemoved(_ id: Int, removed: Bool) async throws -> BestEffortUpdate {
        try BestEffortUpdate.decode(await write("best_efforts/\(id).json", method: "PATCH", body: ["best_effort": ["removed": removed]]))
    }

    func updateVisibility(_ id: Int, to visibility: ActivityVisibility) async throws -> ActivityUpdate {
        try ActivityUpdate.decode(await write("activities/\(id).json", method: "PATCH", body: ["activity": ["visibility": visibility.rawValue]]))
    }

    func deleteActivity(_ id: Int) async throws {
        _ = try await write("activities/\(id).json", method: "DELETE", body: Optional<[String: String]>.none)
    }

    private func okData(_ path: String) async throws -> Data {
        let (data, response) = try await data(for: request(path))
        guard response.statusCode == 200 else { throw HTTPStatusError(status: response.statusCode) }
        return data
    }

    private func write(_ path: String, method: String, body: (some Encodable & Sendable)?) async throws -> Data {
        var request = request(path)
        request.httpMethod = method
        if let body {
            request.httpBody = try JSONEncoder().encode(body)
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        let (data, response) = try await data(for: request)
        guard (200..<300).contains(response.statusCode) else {
            throw APIRequestError(status: response.statusCode, message: APIRequestError.message(from: data))
        }
        return data
    }
}

/// The activity detail screen model. `show` and `streams` load together; the
/// screen shows once both are in. Retirer / Rétablir and Supprimer wait for the
/// rider to confirm; a failed action leaves the screen as it was and shows the
/// server's message.
@MainActor
@Observable
final class ActivityDetailModel {
    enum Phase: Equatable {
        case loading
        case content
        case error
    }

    enum Confirmation: Equatable {
        case removeEffort(Int)
        case restoreEffort(Int)
        case delete
    }

    static let genericActionError = "Une erreur est survenue. Réessayez."

    let activityID: Int
    private(set) var phase: Phase = .loading
    private(set) var detail: ActivityDetail?
    private(set) var streams: ActivityStreams?
    private(set) var map: ActivityMapModel?
    /// The stream index the rider is scrubbing on a chart.
    private(set) var scrubIndex: Int?
    /// The stream indices the rider selected on a chart.
    private(set) var highlightedRange: ClosedRange<Int>?
    /// The metric chart's pick; `nil` shows the first series with data.
    var chartMetric: ChartMetric?
    private(set) var pendingConfirmation: Confirmation?
    private(set) var actionError: String?

    @ObservationIgnored private let api: ActivityDetailAPI
    @ObservationIgnored private let router: NativeRouter
    @ObservationIgnored private var loadTask: Task<Void, Never>?
    @ObservationIgnored private var actionTask: Task<Void, Never>?
    /// The edit form is open, so its dismissal refetches.
    @ObservationIgnored private var editing = false

    init(activityID: Int, api: ActivityDetailAPI, router: NativeRouter) {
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

    func scrub(to index: Int?) {
        scrubIndex = index
        map?.scrub(to: index)
    }

    func highlight(_ range: ClosedRange<Int>?) {
        highlightedRange = range
        map?.highlight(range)
    }

    func formeTapped() {
        router.route("/forme")
    }

    /// Max HR and FTP are set on the profile page.
    func zoneSettingsTapped() {
        router.route("/user")
    }

    /// Shareable or public only.
    var shareURL: URL? {
        guard let detail, detail.visibility != .private else { return nil }
        return detail.shareUrl.flatMap(URL.init(string:))
    }

    func isHighlighted(_ effort: some RangedEffort) -> Bool {
        EffortFormat.isHighlighted(effort, by: highlightedRange, in: streams)
    }

    /// Highlights the effort's stretch on the map; tapping it again clears it.
    func effortTapped(_ effort: some RangedEffort) {
        guard let range = EffortFormat.streamRange(effort, in: streams) else { return }
        highlight(highlightedRange == range ? nil : range)
    }

    func removalTapped(_ effort: ActivityDetail.BestEffort) {
        pendingConfirmation = effort.removed ? .restoreEffort(effort.id) : .removeEffort(effort.id)
    }

    func deleteTapped() {
        pendingConfirmation = .delete
    }

    func confirm() {
        guard let confirmation = pendingConfirmation else { return }
        pendingConfirmation = nil
        switch confirmation {
        case .removeEffort(let id): setRemoved(id, true)
        case .restoreEffort(let id): setRemoved(id, false)
        case .delete: delete()
        }
    }

    func cancelConfirmation() {
        pendingConfirmation = nil
    }

    func dismissActionError() {
        actionError = nil
    }

    func visibilityPicked(_ visibility: ActivityVisibility) {
        guard let detail, visibility != detail.visibility else { return }
        let id = activityID
        perform { [api] in
            let update = try await api.updateVisibility(id, to: visibility)
            self.detail?.visibility = update.visibility
            self.detail?.shareUrl = update.shareUrl
        }
    }

    /// `/edit` presents modally (path configuration).
    func editTapped() {
        editing = true
        router.route("/activities/\(activityID)/edit")
    }

    func modalDismissed() {
        guard editing else { return }
        editing = false
        load()
    }

    func leaderboardTapped(_ effort: ActivityDetail.SegmentEffort) {
        router.route("/segments/\(effort.segmentId)")
    }

    /// `/new` presents modally (path configuration).
    func createSegmentTapped() {
        router.route("/activities/\(activityID)/segments/new")
    }

    /// Waits for the load or action in flight. For tests.
    func settle() async {
        await loadTask?.value
        await actionTask?.value
    }

    private func setRemoved(_ effortID: Int, _ removed: Bool) {
        perform { [api] in
            let update = try await api.setBestEffortRemoved(effortID, removed: removed)
            guard let index = self.detail?.bestEfforts.firstIndex(where: { $0.id == effortID }) else { return }
            self.detail?.bestEfforts[index].removed = update.removed
            self.detail?.bestEfforts[index].rank = update.rank
        }
    }

    /// Back to the Activités list, which refetches when it shows again.
    private func delete() {
        let id = activityID
        perform { [api, router] in
            try await api.deleteActivity(id)
            router.pop()
        }
    }

    private func perform(_ action: @escaping @MainActor () async throws -> Void) {
        actionTask = Task {
            do {
                try await action()
            } catch {
                actionError = (error as? APIRequestError)?.message ?? Self.genericActionError
            }
            actionTask = nil
        }
    }

    /// A refetch keeps the content (and the selection) showing, even if it fails.
    private func load() {
        guard loadTask == nil else { return }
        if detail == nil { phase = .loading }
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
                map?.scrub(to: scrubIndex)
                map?.highlight(highlightedRange)
                phase = .content
            } catch {
                if detail == nil { phase = .error }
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

/// A chart point the rider can point at: `x` is where it's drawn, `index`
/// is its position in the streams.
protocol IndexedSample {
    var index: Int { get }
    var x: Double { get }
}

extension ElevationSample: IndexedSample {
    var x: Double { distance }
}

/// The metric chart's series, in the web's order.
enum ChartMetric: String, CaseIterable, Identifiable {
    case speed
    case cadence
    case power
    case heartRate

    var id: String { rawValue }

    var label: String {
        switch self {
        case .speed: "Vitesse"
        case .cadence: "Cadence"
        case .power: "Puissance"
        case .heartRate: "FC"
        }
    }

    func unit(running: Bool) -> String {
        switch self {
        case .speed: "km/h"
        case .cadence: running ? "spm" : "rpm"
        case .power: "W"
        case .heartRate: "bpm"
        }
    }
}

/// One metric chart sample, against elapsed time.
struct ChartSample: Equatable, IndexedSample {
    let index: Int
    /// Seconds from the start.
    let elapsed: Int
    let value: Double

    var x: Double { Double(elapsed) }
}

/// The selection model: turns what the rider points at on a chart into stream
/// indices, which the map draws as a marker (one index) or a highlight (a range).
/// Samples are in stream order, so `x` only grows.
enum ChartSelection {
    /// The nearest sample's index to a chart position.
    static func index(at x: Double?, in samples: [some IndexedSample]) -> Int? {
        guard let x, !samples.isEmpty else { return nil }
        var low = 0
        var high = samples.count - 1
        while low < high {
            let mid = (low + high) / 2
            if samples[mid].x < x { low = mid + 1 } else { high = mid }
        }
        if low > 0, x - samples[low - 1].x <= samples[low].x - x {
            return samples[low - 1].index
        }
        return samples[low].index
    }

    /// The first through last index of the samples inside a chart range.
    static func range(_ xs: ClosedRange<Double>?, in samples: [some IndexedSample]) -> ClosedRange<Int>? {
        guard let xs else { return nil }
        let inside = samples.filter { xs.contains($0.x) }
        guard let first = inside.first, let last = inside.last else { return nil }
        return first.index...last.index
    }

    /// Where a stream index is drawn, if this chart has a sample there.
    static func position(of index: Int?, in samples: [some IndexedSample]) -> Double? {
        guard let index else { return nil }
        return samples.first { $0.index == index }?.x
    }
}

/// One row of a zones table.
struct ZoneRow: Equatable, Identifiable {
    let zone: Int
    let label: String
    let range: String
    let time: String
    let percent: Int
    var id: Int { zone }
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

    /// The series with data, so the picker never offers an empty chart.
    static func chartMetrics(_ streams: ActivityStreams?) -> [ChartMetric] {
        guard let streams else { return [] }
        return ChartMetric.allCases.filter { chartSamples(streams, $0).count >= 2 }
    }

    /// A metric against elapsed time, skipping moments without a reading. Speed in km/h.
    static func chartSamples(_ streams: ActivityStreams, _ metric: ChartMetric) -> [ChartSample] {
        let values: [Double?] = switch metric {
        case .speed: streams.speed.map { $0.map { $0 * 3.6 } }
        case .cadence: streams.cadence
        case .power: streams.power
        case .heartRate: streams.heartRate.map { $0.map(Double.init) }
        }
        return values.indices.compactMap { index in
            guard let value = values[index], streams.elapsedS.indices.contains(index) else { return nil }
            return ChartSample(index: index, elapsed: streams.elapsedS[index], value: value)
        }
    }

    /// At most about `limit` evenly spaced samples, first and last kept: Swift
    /// Charts slows down with thousands of marks, and a phone can't show them anyway.
    static func thinned<Sample>(_ samples: [Sample], limit: Int = 300) -> [Sample] {
        guard samples.count > limit, limit > 1 else { return samples }
        let step = Int((Double(samples.count) / Double(limit - 1)).rounded(.up))
        var kept = stride(from: 0, to: samples.count, by: step).map { samples[$0] }
        if (samples.count - 1) % step != 0 { kept.append(samples[samples.count - 1]) }
        return kept
    }

    /// `1:02` (h:mm) from seconds, for the chart's time axis.
    static func elapsed(_ seconds: Double) -> String {
        let minutes = Int(seconds) / 60
        return String(format: "%d:%02d", minutes / 60, minutes % 60)
    }

    static func effortValue(_ score: ActivityDetail.EffortScore) -> String {
        "\(Int(score.value.rounded()))"
    }

    static func effortBand(_ score: ActivityDetail.EffortScore) -> String? {
        switch score.band {
        case "much_easier": "Bien plus facile que d’habitude"
        case "easier": "Plus facile que d’habitude"
        case "typical": "Dans vos habitudes"
        case "harder": "Plus dur que d’habitude"
        case "much_harder": "Bien plus dur que d’habitude"
        default: nil
        }
    }

    static func zoneRows(heartRate zones: [ActivityDetail.HeartRateZone]) -> [ZoneRow] {
        let labels = ["Récupération", "Endurance", "Aérobie", "Seuil", "Anaérobie"]
        return zones.map { zone in
            ZoneRow(zone: zone.zone, label: zoneLabel(zone.zone, labels), range: zoneRange(min: zone.minBpm, max: zone.maxBpm),
                    time: zoneTime(zone.seconds), percent: zone.percent)
        }
    }

    static func zoneRows(power zones: [ActivityDetail.PowerZone]) -> [ZoneRow] {
        let labels = ["Récupération active", "Endurance", "Tempo", "Seuil", "VO2max", "Anaérobie", "Neuromusculaire"]
        return zones.map { zone in
            ZoneRow(zone: zone.zone, label: zoneLabel(zone.zone, labels), range: zoneRange(min: zone.minWatts, max: zone.maxWatts),
                    time: zoneTime(zone.seconds), percent: zone.percent)
        }
    }

    /// `1:05`, or `1:02:05` from an hour; `—` for no time in the zone.
    static func zoneTime(_ seconds: Int) -> String {
        guard seconds > 0 else { return "—" }
        let (hours, minutes, secs) = (seconds / 3600, seconds % 3600 / 60, seconds % 60)
        return hours > 0 ? String(format: "%d:%02d:%02d", hours, minutes, secs) : String(format: "%d:%02d", minutes, secs)
    }

    /// The JSON doesn't say whether a max HR is set: zones missing despite a
    /// heart-rate reading is the web's "set your max HR" case.
    static func showsMaxHeartRateHint(_ activity: ActivityDetail) -> Bool {
        activity.heartRateZones == nil && activity.avgHeartRate != nil
    }

    /// Likewise for FTP: the web needs a normalized power for power zones.
    static func showsFTPHint(_ activity: ActivityDetail) -> Bool {
        activity.powerZones == nil && activity.normalizedPower != nil
    }

    private static func zoneLabel(_ zone: Int, _ names: [String]) -> String {
        names.indices.contains(zone - 1) ? "Z\(zone) · \(names[zone - 1])" : "Z\(zone)"
    }

    private static func zoneRange(min: Int, max: Int?) -> String {
        if min == 0, let max { return "< \(max)" }
        guard let max else { return "≥ \(min)" }
        return "\(min)–\(max)"
    }

    static func gearSymbol(_ kind: String) -> String {
        kind == "shoes" ? "shoeprints.fill" : "bicycle"
    }

    private static let french = Locale(identifier: "fr_FR")
}

/// Best and segment effort rows, after the web's `best_efforts_helper`.
enum EffortFormat {
    static func label(_ effort: ActivityDetail.BestEffort) -> String {
        let name = keyLabels[effort.key] ?? effort.key
        return effort.isPower ? "Puissance \(name)" : name
    }

    /// The time a distance effort took, or the watts a power effort held.
    static func value(_ effort: ActivityDetail.BestEffort) -> String {
        if effort.isPower, let watts = effort.averagePower { return "\(Int(watts.rounded())) W" }
        return time(effort.elapsedSeconds)
    }

    /// Pace when running, speed otherwise; nothing for power.
    static func rate(_ effort: ActivityDetail.BestEffort, running: Bool) -> String? {
        guard !effort.isPower, let meters = effort.meters, effort.elapsedSeconds > 0 else { return nil }
        return running
            ? ActivityDetailFormat.pace(distance: meters, seconds: Int(effort.elapsedSeconds.rounded()))
            : ActivityDetailFormat.speed(meters / effort.elapsedSeconds)
    }

    static func rank(_ rank: Int?) -> String? {
        switch rank {
        case 1: "PR"
        case 2: "2e"
        case 3: "3e"
        default: nil
        }
    }

    /// `1:30`, or `1:02:05` from an hour.
    static func time(_ seconds: Double) -> String {
        let total = Int(seconds.rounded())
        let (hours, minutes, secs) = (total / 3600, total % 3600 / 60, total % 60)
        return hours > 0 ? String(format: "%d:%02d:%02d", hours, minutes, secs) : String(format: "%d:%02d", minutes, secs)
    }

    static func streamRange(_ effort: some RangedEffort, in streams: ActivityStreams?) -> ClosedRange<Int>? {
        streamRange(startS: effort.startS, endS: effort.endS, in: streams)
    }

    static func isHighlighted(_ effort: some RangedEffort, by range: ClosedRange<Int>?, in streams: ActivityStreams?) -> Bool {
        range != nil && streamRange(effort, in: streams) == range
    }

    /// The stream indices whose elapsed time falls inside the effort.
    static func streamRange(startS: Int?, endS: Int?, in streams: ActivityStreams?) -> ClosedRange<Int>? {
        guard let startS, let endS, let elapsed = streams?.elapsedS,
              let first = elapsed.firstIndex(where: { $0 >= startS }),
              let last = elapsed.lastIndex(where: { $0 <= endS }),
              first <= last else { return nil }
        return first...last
    }

    /// The web's `Segment::CATEGORIES`, and a track to cut the segment from.
    static func canCreateSegment(_ activity: ActivityDetail) -> Bool {
        activity.track != nil && ["cycling", "running"].contains(activity.sportCategory)
    }

    private static let keyLabels: [String: String] = [
        "400m": "400 m", "half_mile": "½ mile", "1k": "1 km", "1_mile": "1 mile", "2_miles": "2 miles",
        "5k": "5 km", "10k": "10 km", "15k": "15 km", "10_miles": "10 miles", "20k": "20 km",
        "half_marathon": "Semi-marathon", "30k": "30 km", "marathon": "Marathon", "40k": "40 km",
        "50k": "50 km", "50_miles": "50 miles", "80k": "80 km", "90k": "90 km", "100k": "100 km",
        "100_miles": "100 miles", "180k": "180 km",
        "power_5s": "5 s", "power_30s": "30 s", "power_1m": "1 min", "power_5m": "5 min",
        "power_10m": "10 min", "power_20m": "20 min", "power_30m": "30 min", "power_1h": "1 h", "power_2h": "2 h",
    ]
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
