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

@Suite("Activity detail charts, effort and zones")
struct ActivityDetailSectionsFormatTests {
    @Test("decodes the effort score and both zone sets")
    func decodesEffortAndZones() throws {
        let activity = try ActivityDetail.decode(golden("activity_show"))

        #expect(activity.effortScore == ActivityDetail.EffortScore(value: 87.5, band: nil, source: "heart_rate"))
        #expect(activity.heartRateZones?.count == 5)
        #expect(activity.heartRateZones?.last == ActivityDetail.HeartRateZone(zone: 5, minBpm: 171, maxBpm: nil, seconds: 17, percent: 14))
        #expect(activity.powerZones?.count == 7)
        #expect(activity.powerZones?[1] == ActivityDetail.PowerZone(zone: 2, minWatts: 138, maxWatts: 188, seconds: 48, percent: 40))
    }

    @Test("no effort or zones in the no-sensors golden")
    func noSensorsHasNoZones() throws {
        let activity = try ActivityDetail.decode(golden("activity_show_no_sensors"))

        #expect(activity.effortScore == nil)
        #expect(activity.heartRateZones == nil)
        #expect(activity.powerZones == nil)
    }

    @Test("the picker offers only the series that have data, in the web's order")
    func chartMetrics() throws {
        let full = try ActivityStreams.decode(golden("activity_streams_long"))
        #expect(ActivityDetailFormat.chartMetrics(full) == [.speed, .cadence, .power, .heartRate])

        let speedOnly = ActivityStreams.fixture(speed: [5, nil, 6])
        #expect(ActivityDetailFormat.chartMetrics(speedOnly) == [.speed])
        #expect(ActivityDetailFormat.chartMetrics(.fixture()) == [])
    }

    @Test("chart samples plot each metric against elapsed time, speed in km/h, skipping gaps")
    func chartSamples() {
        let streams = ActivityStreams.fixture(speed: [5, nil, 10], heartRate: [120, 130, nil])

        #expect(ActivityDetailFormat.chartSamples(streams, .speed) == [
            ChartSample(index: 0, elapsed: 0, value: 18),
            ChartSample(index: 2, elapsed: 2, value: 36),
        ])
        #expect(ActivityDetailFormat.chartSamples(streams, .heartRate).map(\.value) == [120, 130])
    }

    @Test("units follow the sport: cadence reads spm when running")
    func units() {
        #expect(ChartMetric.speed.unit(running: false) == "km/h")
        #expect(ChartMetric.cadence.unit(running: false) == "rpm")
        #expect(ChartMetric.cadence.unit(running: true) == "spm")
        #expect(ChartMetric.power.unit(running: true) == "W")
        #expect(ChartMetric.heartRate.unit(running: false) == "bpm")
        #expect(ChartMetric.allCases.map(\.label) == ["Vitesse", "Cadence", "Puissance", "FC"])
    }

    @Test("charts thin long series to evenly spaced samples, keeping both ends")
    func thinned() {
        #expect(ActivityDetailFormat.thinned(Array(0..<10), limit: 20) == Array(0..<10))
        #expect(ActivityDetailFormat.thinned(Array(0..<10), limit: 4) == [0, 4, 8, 9])
        #expect(ActivityDetailFormat.thinned(Array(0..<11), limit: 4) == [0, 4, 8, 10])
        let long = ActivityDetailFormat.thinned(Array(0..<14_400))
        #expect(long.count <= 301)
        #expect(long.first == 0)
        #expect(long.last == 14_399)
    }

    @Test("elapsed time reads h:mm")
    func elapsed() {
        #expect(ActivityDetailFormat.elapsed(0) == "0:00")
        #expect(ActivityDetailFormat.elapsed(905) == "0:15")
        #expect(ActivityDetailFormat.elapsed(3725) == "1:02")
    }

    @Test("the effort score rounds and names its band")
    func effortScore() {
        let score = ActivityDetail.EffortScore(value: 87.5, band: "harder", source: "power")
        #expect(ActivityDetailFormat.effortValue(score) == "88")
        #expect(ActivityDetailFormat.effortBand(score) == "Plus dur que d’habitude")
        #expect(ActivityDetailFormat.effortBand(.init(value: 10, band: nil, source: "heart_rate")) == nil)
        #expect(ActivityDetailFormat.effortBand(.init(value: 10, band: "much_easier", source: "heart_rate")) == "Bien plus facile que d’habitude")
    }

    @Test("heart-rate zone rows read like the web table")
    func heartRateRows() throws {
        let activity = try ActivityDetail.decode(golden("activity_show"))
        let rows = ActivityDetailFormat.zoneRows(heartRate: try #require(activity.heartRateZones))

        #expect(rows.map(\.label) == ["Z1 · Récupération", "Z2 · Endurance", "Z3 · Aérobie", "Z4 · Seuil", "Z5 · Anaérobie"])
        #expect(rows.map(\.range) == ["< 114", "114–133", "133–152", "152–171", "≥ 171"])
        #expect(rows.map(\.time) == ["—", "0:26", "0:38", "0:38", "0:17"])
        #expect(rows.map(\.percent) == [0, 22, 32, 32, 14])
    }

    @Test("power zone rows name all seven zones")
    func powerRows() throws {
        let activity = try ActivityDetail.decode(golden("activity_show"))
        let rows = ActivityDetailFormat.zoneRows(power: try #require(activity.powerZones))

        #expect(rows.map(\.label).last == "Z7 · Neuromusculaire")
        #expect(rows.map(\.range) == ["< 138", "138–188", "188–225", "225–263", "263–300", "300–375", "≥ 375"])
    }

    @Test("zone time reads m:ss, then h:mm:ss from an hour")
    func zoneTime() {
        #expect(ActivityDetailFormat.zoneTime(0) == "—")
        #expect(ActivityDetailFormat.zoneTime(65) == "1:05")
        #expect(ActivityDetailFormat.zoneTime(3725) == "1:02:05")
    }

    @Test("hints to set max HR / FTP show when there's data but no zones")
    func hints() throws {
        let full = try ActivityDetail.decode(golden("activity_show"))
        #expect(!ActivityDetailFormat.showsMaxHeartRateHint(full))
        #expect(!ActivityDetailFormat.showsFTPHint(full))

        let noGPS = try ActivityDetail.decode(golden("activity_show_no_gps"))
        #expect(!ActivityDetailFormat.showsMaxHeartRateHint(noGPS))
        // Average power without a normalized power isn't enough for power zones on the web either.
        #expect(!ActivityDetailFormat.showsFTPHint(noGPS))

        let noSensors = try ActivityDetail.decode(golden("activity_show_no_sensors"))
        #expect(!ActivityDetailFormat.showsMaxHeartRateHint(noSensors))
        #expect(!ActivityDetailFormat.showsFTPHint(noSensors))

        let unset = try ActivityDetail.decode(goldenWithoutZones())
        #expect(ActivityDetailFormat.showsMaxHeartRateHint(unset))
        #expect(ActivityDetailFormat.showsFTPHint(unset))
    }
}

@Suite("ChartSelection")
struct ChartSelectionTests {
    private let samples = [
        ChartSample(index: 0, elapsed: 0, value: 1),
        ChartSample(index: 2, elapsed: 8, value: 1),
        ChartSample(index: 3, elapsed: 12, value: 1),
        ChartSample(index: 7, elapsed: 28, value: 1),
    ]

    @Test("a chart position scrubs to the nearest sample's stream index")
    func nearest() {
        #expect(ChartSelection.index(at: nil, in: samples) == nil)
        #expect(ChartSelection.index(at: -5, in: samples) == 0)
        #expect(ChartSelection.index(at: 9, in: samples) == 2)
        #expect(ChartSelection.index(at: 11, in: samples) == 3)
        #expect(ChartSelection.index(at: 100, in: samples) == 7)
        #expect(ChartSelection.index(at: 5, in: [ChartSample]()) == nil)
    }

    @Test("the elevation profile scrubs by distance")
    func elevation() {
        let profile = [
            ElevationSample(index: 0, distance: 0, altitude: 100),
            ElevationSample(index: 4, distance: 1.5, altitude: 110),
        ]
        #expect(ChartSelection.index(at: 1.2, in: profile) == 4)
    }

    @Test("a chart range highlights the stream indices it spans")
    func range() {
        #expect(ChartSelection.range(nil, in: samples) == nil)
        #expect(ChartSelection.range(7...20, in: samples) == 2...3)
        #expect(ChartSelection.range(-10...100, in: samples) == 0...7)
        #expect(ChartSelection.range(13...20, in: samples) == nil)
    }

    @Test("a stream index maps back to the chart position it's drawn at")
    func position() {
        #expect(ChartSelection.position(of: 3, in: samples) == 12)
        #expect(ChartSelection.position(of: 1, in: samples) == nil)
        #expect(ChartSelection.position(of: nil, in: samples) == nil)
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

    @Test("scrubbing a chart moves the map marker, and none where the point has no position")
    func scrub() async throws {
        api.detail = .success(try ActivityDetail.decode(golden("activity_show")))
        api.streams = .success(.fixture(coordinate: [[2.35, 48.85], nil, [2.36, 48.86]]))
        let model = model()
        model.appeared()
        await model.settle()

        model.scrub(to: 2)
        #expect(model.scrubIndex == 2)
        #expect(model.map?.scrubPoint?.latitude == 48.86)

        model.scrub(to: 1)
        #expect(model.scrubIndex == 1)
        #expect(model.map?.scrubPoint == nil)

        model.scrub(to: nil)
        #expect(model.scrubIndex == nil)
        #expect(model.map?.scrubPoint == nil)
    }

    @Test("a selected range highlights on the map, and clears")
    func highlight() async throws {
        api.detail = .success(try ActivityDetail.decode(golden("activity_show")))
        api.streams = .success(.fixture(coordinate: [[2.35, 48.85], nil, [2.36, 48.86], [2.37, 48.87]]))
        let model = model()
        model.appeared()
        await model.settle()

        model.highlight(1...3)
        #expect(model.highlightedRange == 1...3)
        #expect(model.map?.highlightedTrack.map(\.longitude) == [2.36, 2.37])

        model.highlight(nil)
        #expect(model.highlightedRange == nil)
        #expect(model.map?.highlightedTrack.isEmpty == true)
    }

    @Test("scrubbing without GPS still tracks the selection for the charts")
    func scrubWithoutMap() async throws {
        api.detail = .success(try ActivityDetail.decode(golden("activity_show_no_gps")))
        api.streams = .success(.fixture(altitude: [100, 110]))
        let model = model()
        model.appeared()
        await model.settle()

        model.scrub(to: 1)

        #expect(model.map == nil)
        #expect(model.scrubIndex == 1)
    }

    @Test("the picked chart metric sticks")
    func chartMetric() {
        let model = model()
        #expect(model.chartMetric == nil)
        model.chartMetric = .power
        #expect(model.chartMetric == .power)
    }

    @Test("the effort score's link pushes Forme")
    func forme() {
        let model = model()
        model.formeTapped()
        #expect(router.routed == ["/forme"])
    }

    @Test("the max HR / FTP hints push the profile settings")
    func zoneSettings() {
        let model = model()
        model.zoneSettingsTapped()
        #expect(router.routed == ["/user"])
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
        altitude: [Double?]? = nil,
        speed: [Double?]? = nil,
        heartRate: [Int?]? = nil
    ) -> ActivityStreams {
        let count = [distance?.count, coordinate?.count, altitude?.count, speed?.count, heartRate?.count]
            .compactMap { $0 }.max() ?? 0
        let empty = [Double?](repeating: nil, count: count)
        return ActivityStreams(
            elapsedS: Array(0..<count),
            distance: distance ?? empty,
            coordinate: coordinate ?? [[Double]?](repeating: nil, count: count),
            altitude: altitude ?? empty,
            speed: speed ?? empty, cadence: empty, power: empty,
            heartRate: heartRate ?? [Int?](repeating: nil, count: count)
        )
    }
}

/// The full activity golden as served to a rider who hasn't set a max HR or FTP.
private func goldenWithoutZones() throws -> Data {
    var json = try #require(try JSONSerialization.jsonObject(with: golden("activity_show")) as? [String: Any])
    json["heart_rate_zones"] = NSNull()
    json["power_zones"] = NSNull()
    return try JSONSerialization.data(withJSONObject: json)
}

private final class DetailFakeRouter: NativeRouter {
    var routed: [String] = []
    func route(_ path: String) { routed.append(path) }
    func pop() {}
}

@MainActor
private final class FakeDetailAPI: ActivityDetailAPI, @unchecked Sendable {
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

    func setBestEffortRemoved(_ id: Int, removed: Bool) async throws -> BestEffortUpdate { throw URLError(.badURL) }
    func updateVisibility(_ id: Int, to visibility: ActivityVisibility) async throws -> ActivityUpdate { throw URLError(.badURL) }
    func deleteActivity(_ id: Int) async throws { throw URLError(.badURL) }

    private func waitForBoth() async {
        guard holdUntilBothStarted else { return }
        while calls.count < 2 { await Task.yield() }
    }
}
