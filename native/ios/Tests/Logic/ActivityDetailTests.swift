import CoreLocation
import Foundation
import Testing

private func golden(_ name: String) throws -> Data {
    let url = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .appending(path: "../../../../test/fixtures/api/\(name).json")
        .standardized
    return try Data(contentsOf: url)
}

/// The Rails golden files (test/fixtures/api) are the contract; the decoders read them as committed.
@Suite("Activity detail decoding")
struct ActivityDetailDecodingTests {
    @Test("decodes the full activity golden")
    func full() throws {
        let activity = try ActivityDetail.decode(golden("activity_show"))

        #expect(activity.id == 9001)
        #expect(activity.name == "Sortie 9001")
        #expect(activity.sport == "bike")
        #expect(activity.sportCategory == "cycling")
        #expect(activity.startTime == ISO8601DateFormatter().date(from: "2026-01-10T08:00:00Z"))
        #expect(activity.location == "Paris")
        #expect(activity.distance == 5000)
        #expect(activity.movingTime == 120)
        #expect(activity.totalElevationGain == 120)
        #expect(activity.avgSpeed == 41.667)
        #expect(activity.maxSpeed == 12.5)
        #expect(activity.avgHeartRate == 150)
        #expect(activity.maxHeartRate == 179)
        #expect(activity.avgPower == 198)
        #expect(activity.normalizedPower == 180)
        #expect(activity.maxPower == 245)
        #expect(activity.avgCadence == 85)
        #expect(activity.description == "Super sortie")
        #expect(activity.gear == ActivityDetail.Gear(id: 411629426, name: "Vélo de course", kind: "bike"))
        #expect(activity.track?.coordinates == [[2.35, 48.85], [2.35595, 48.85357]])
    }

    @Test("decodes the no-GPS golden without a track or gear")
    func noGPS() throws {
        let activity = try ActivityDetail.decode(golden("activity_show_no_gps"))

        #expect(activity.track == nil)
        #expect(activity.gear == nil)
        #expect(activity.description == nil)
        #expect(activity.normalizedPower == nil)
    }

    @Test("decodes the no-sensors golden without heart rate, power or cadence")
    func noSensors() throws {
        let activity = try ActivityDetail.decode(golden("activity_show_no_sensors"))

        #expect(activity.avgHeartRate == nil)
        #expect(activity.maxHeartRate == nil)
        #expect(activity.avgPower == nil)
        #expect(activity.maxPower == nil)
        #expect(activity.avgCadence == nil)
        #expect(activity.track != nil)
    }

    @Test("decodes the streams golden as aligned series")
    func streams() throws {
        let streams = try ActivityStreams.decode(golden("activity_streams_long"))

        #expect(streams.elapsedS.count == 925)
        for series in [streams.distance.count, streams.coordinate.count, streams.altitude.count,
                       streams.speed.count, streams.cadence.count, streams.power.count, streams.heartRate.count] {
            #expect(series == 925)
        }
        #expect(streams.elapsedS.prefix(3) == [0, 4, 8])
        #expect(streams.coordinate.first == [2.35, 48.85])
        #expect(streams.altitude.first == 100)
        #expect(streams.heartRate.first == 120)
    }
}

@Suite("ActivityDetailFormat")
struct ActivityDetailFormatTests {
    private let paris = TimeZone(identifier: "Europe/Paris")!

    @Test("the subtitle is the French date and time, then the place")
    func subtitle() throws {
        let activity = try ActivityDetail.decode(golden("activity_show"))
        #expect(ActivityDetailFormat.subtitle(activity, timeZone: paris) == "samedi 10 janvier 2026 à 09:00 · Paris")
    }

    @Test("a cycling activity reads its speeds, heart rate, power and cadence")
    func cyclingMetrics() throws {
        let metrics = ActivityDetailFormat.metrics(try ActivityDetail.decode(golden("activity_show")))

        #expect(metrics.map(\.label) == [
            "Distance", "Durée de déplacement", "Dénivelé positif", "Vitesse moyenne", "Vitesse max",
            "FC moyenne", "FC max", "Puissance moyenne", "Puissance pondérée", "Puissance max", "Cadence moyenne",
        ])
        #expect(metrics.map(\.value) == [
            "5,0 km", "2 min", "120 m", "150,0 km/h", "45,0 km/h",
            "150 bpm", "179 bpm", "198 W", "180 W", "245 W", "85 rpm",
        ])
    }

    @Test("without sensors only distance, time, climbing and speeds remain")
    func noSensorMetrics() throws {
        let metrics = ActivityDetailFormat.metrics(try ActivityDetail.decode(golden("activity_show_no_sensors")))

        #expect(metrics.map(\.label) == ["Distance", "Durée de déplacement", "Dénivelé positif", "Vitesse moyenne", "Vitesse max"])
    }

    @Test("a running activity reads pace instead of average speed, and cadence in spm")
    func runningMetrics() throws {
        let json = try String(decoding: golden("activity_show"), as: UTF8.self)
            .replacingOccurrences(of: "\"sport_category\": \"cycling\"", with: "\"sport_category\": \"running\"")
            .replacingOccurrences(of: "\"moving_time\": 120", with: "\"moving_time\": 1560")
        let metrics = ActivityDetailFormat.metrics(try ActivityDetail.decode(Data(json.utf8)))

        #expect(metrics.first { $0.label == "Allure moyenne" }?.value == "5:12 /km")
        #expect(!metrics.contains { $0.label == "Vitesse moyenne" })
        #expect(metrics.first { $0.label == "Cadence moyenne" }?.value == "85 spm")
    }

    @Test("pace is absent without a distance")
    func paceWithoutDistance() {
        #expect(ActivityDetailFormat.pace(distance: nil, seconds: 600) == nil)
        #expect(ActivityDetailFormat.pace(distance: 0, seconds: 600) == nil)
    }

    @Test("the elevation profile plots altitude against kilometres")
    func elevationProfile() throws {
        let samples = try #require(ActivityDetailFormat.elevationProfile(ActivityStreams.decode(golden("activity_streams_long"))))

        #expect(samples.count == 925)
        #expect(samples[1] == ElevationSample(index: 1, distance: 0.0198, altitude: 104))
    }

    @Test("no profile without altitude data")
    func noElevation() {
        let streams = ActivityStreams.fixture(altitude: [nil, nil, nil])
        #expect(ActivityDetailFormat.elevationProfile(streams) == nil)
        #expect(ActivityDetailFormat.elevationProfile(nil) == nil)
    }

    @Test("points without altitude or distance are skipped")
    func gaps() {
        let streams = ActivityStreams.fixture(distance: [0, nil, 200, 300], altitude: [10, 11, nil, 13])
        #expect(ActivityDetailFormat.elevationProfile(streams)?.map(\.index) == [0, 3])
    }
}

@Suite("ActivityMapModel")
struct ActivityMapModelTests {
    private let track = ActivityDetail.Track(coordinates: [[2.35, 48.85], [2.36, 48.86]])

    @Test("no map without GPS")
    func noGPS() {
        #expect(ActivityMapModel(track: nil, streams: nil) == nil)
        #expect(ActivityMapModel(track: .init(coordinates: [[2.35, 48.85]]), streams: nil) == nil)
    }

    @Test("the track's GeoJSON becomes coordinates and a framing box")
    func trackFraming() throws {
        let map = try #require(ActivityMapModel(track: track, streams: nil))

        #expect(map.track.map(\.latitude) == [48.85, 48.86])
        #expect(map.track.map(\.longitude) == [2.35, 2.36])
        #expect(map.framing == .box(minLat: 48.85, minLon: 2.35, maxLat: 48.86, maxLon: 2.36))
    }

    @Test("scrubbing points at the stream index's position, nothing where it has none")
    func scrub() throws {
        let streams = ActivityStreams.fixture(coordinate: [[2.35, 48.85], nil, [2.36, 48.86]])
        var map = try #require(ActivityMapModel(track: track, streams: streams))
        #expect(map.scrubPoint == nil)

        map.scrub(to: 2)
        #expect(map.scrubPoint?.latitude == 48.86)
        map.scrub(to: 1)
        #expect(map.scrubPoint == nil)
        map.scrub(to: 99)
        #expect(map.scrubPoint == nil)
    }

    @Test("a highlighted range keeps its positioned points, clamped to the streams")
    func highlight() throws {
        let streams = ActivityStreams.fixture(coordinate: [[2.35, 48.85], nil, [2.36, 48.86], [2.37, 48.87]])
        var map = try #require(ActivityMapModel(track: track, streams: streams))
        #expect(map.highlightedTrack.isEmpty)

        map.highlight(1...9)
        #expect(map.highlightedTrack.map(\.longitude) == [2.36, 2.37])
        map.highlight(nil)
        #expect(map.highlightedTrack.isEmpty)
    }
}

@Suite("ActivityDetailModel")
@MainActor
struct ActivityDetailModelTests {
    private let api = FakeDetailAPI()
    private let router = DetailFakeRouter()

    private func model() -> ActivityDetailModel {
        ActivityDetailModel(activityID: 9001, api: api, router: router)
    }

    @Test("appearing fetches show and streams together, then shows the content")
    func load() async throws {
        api.detail = .success(try ActivityDetail.decode(golden("activity_show")))
        api.streams = .success(try ActivityStreams.decode(golden("activity_streams_long")))
        let model = model()

        model.appeared()
        #expect(model.phase == .loading)
        await model.settle()

        #expect(api.calls.sorted() == ["show 9001", "streams 9001"])
        #expect(model.phase == .content)
        #expect(model.detail?.name == "Sortie 9001")
        #expect(model.streams?.elapsedS.count == 925)
        #expect(model.map?.track.count == 2)
    }

    @Test("both requests are in flight at once")
    func concurrent() async throws {
        api.detail = .success(try ActivityDetail.decode(golden("activity_show")))
        api.streams = .success(try ActivityStreams.decode(golden("activity_streams_long")))
        api.holdUntilBothStarted = true
        let model = model()

        model.appeared()
        await model.settle()

        #expect(model.phase == .content)
    }

    @Test("no map model without GPS")
    func noGPS() async throws {
        api.detail = .success(try ActivityDetail.decode(golden("activity_show_no_gps")))
        api.streams = .success(.fixture())
        let model = model()

        model.appeared()
        await model.settle()

        #expect(model.phase == .content)
        #expect(model.map == nil)
    }

    @Test("a failed request shows the error, and retry loads again")
    func errorThenRetry() async throws {
        api.detail = .success(try ActivityDetail.decode(golden("activity_show")))
        api.streams = .failure(URLError(.timedOut))
        let model = model()

        model.appeared()
        await model.settle()
        #expect(model.phase == .error)

        api.streams = .success(.fixture())
        model.retry()
        await model.settle()
        #expect(model.phase == .content)
    }

    @Test("appearing again once loaded fetches nothing")
    func reappear() async throws {
        api.detail = .success(try ActivityDetail.decode(golden("activity_show")))
        api.streams = .success(.fixture())
        let model = model()

        model.appeared()
        await model.settle()
        model.appeared()
        await model.settle()

        #expect(api.calls.count == 2)
    }

    @Test("tapping the gear line routes to the gear page")
    func gear() async throws {
        api.detail = .success(try ActivityDetail.decode(golden("activity_show")))
        api.streams = .success(.fixture())
        let model = model()
        model.appeared()
        await model.settle()

        model.gearTapped()

        #expect(router.routed == ["/gears/411629426"])
    }
}

@Suite("NativeActivityDetailSwitch")
struct NativeActivityDetailSwitchTests {
    private func id(_ path: String, enabled: Bool = true) -> Int? {
        NativeActivityDetailSwitch.activityID(for: URL(string: "http://localhost:3000\(path)")!, enabled: enabled)
    }

    @Test("maps an activity URL to its id when on")
    func on() {
        #expect(id("/activities/42") == 42)
    }

    @Test("leaves everything to the web when off")
    func off() {
        #expect(id("/activities/42", enabled: false) == nil)
    }

    @Test("leaves other activity URLs alone")
    func otherURLs() {
        #expect(id("/activities") == nil)
        #expect(id("/activities/new") == nil)
        #expect(id("/activities/42/edit") == nil)
        #expect(id("/activities/42.gpx") == nil)
        #expect(id("/gears/42") == nil)
    }
}

// MARK: - Fakes

extension ActivityStreams {
    static func fixture(
        distance: [Double?]? = nil,
        coordinate: [[Double]?]? = nil,
        altitude: [Double?]? = nil
    ) -> ActivityStreams {
        let count = [distance?.count, coordinate?.count, altitude?.count].compactMap { $0 }.max() ?? 0
        let empty = [Double?](repeating: nil, count: count)
        return ActivityStreams(
            elapsedS: Array(0..<count),
            distance: distance ?? empty,
            coordinate: coordinate ?? [[Double]?](repeating: nil, count: count),
            altitude: altitude ?? empty,
            speed: empty, cadence: empty, power: empty,
            heartRate: [Int?](repeating: nil, count: count)
        )
    }
}

private final class DetailFakeRouter: NativeRouter {
    var routed: [String] = []
    func route(_ path: String) { routed.append(path) }
}

@MainActor
private final class FakeDetailAPI: ActivityDetailFetching, @unchecked Sendable {
    var detail: Result<ActivityDetail, Error> = .failure(URLError(.badURL))
    var streams: Result<ActivityStreams, Error> = .failure(URLError(.badURL))
    /// Each request waits for the other to start, so a sequential load would hang.
    var holdUntilBothStarted = false
    private(set) var calls: [String] = []

    func activity(_ id: Int) async throws -> ActivityDetail {
        calls.append("show \(id)")
        await waitForBoth()
        return try detail.get()
    }

    func streams(_ id: Int) async throws -> ActivityStreams {
        calls.append("streams \(id)")
        await waitForBoth()
        return try streams.get()
    }

    private func waitForBoth() async {
        guard holdUntilBothStarted else { return }
        while calls.count < 2 { await Task.yield() }
    }
}
