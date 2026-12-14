import SwiftUI
import Testing
import UIKit
@testable import Velo

@Suite("Activity detail snapshots")
@MainActor
struct ActivityDetailSnapshotTests {
    private static let paris = TimeZone(identifier: "Europe/Paris")!

    private static func golden(_ name: String) throws -> Data {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .appending(path: "../../../../test/fixtures/api/\(name).json")
            .standardized
        return try Data(contentsOf: url)
    }

    private func assertScreen(_ show: String, height: CGFloat, testName: String = #function) async throws {
        let detail = try ActivityDetail.decode(Self.golden(show))
        let streams = try ActivityStreams.decode(Self.golden("activity_streams_long"))
        let content = ActivityDetailContent(
            phase: .content,
            detail: detail,
            streams: streams,
            map: ActivityMapModel(track: detail.track, streams: streams),
            timeZone: Self.paris
        ) { _ in MapPlaceholder() }
        try await assertImage(content, size: CGSize(width: 390, height: height), testName: testName)
    }

    private func assertImage(_ view: some View, size: CGSize, testName: String) async throws {
        let scene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(origin: .zero, size: size)
        let host = UIHostingController(rootView: view)
        window.rootViewController = host
        window.isHidden = false
        defer {
            window.isHidden = true
            window.rootViewController = nil
        }
        host.view.layoutIfNeeded()
        try await Task.sleep(for: .milliseconds(200))
        ImageSnapshots.assert(host.view, size: size, testName: testName)
    }

    @Test("full activity")
    func fullActivity() async throws {
        try await assertScreen("activity_show", height: 2250)
    }

    @Test("no GPS: no map")
    func noGPS() async throws {
        try await assertScreen("activity_show_no_gps", height: 1350)
    }

    @Test("no sensors: speeds only")
    func noSensors() async throws {
        try await assertScreen("activity_show_no_sensors", height: 1130)
    }

    @Test("error")
    func error() async throws {
        let content = ActivityDetailContent(phase: .error, detail: nil, streams: nil, map: nil) { _ in MapPlaceholder() }
        try await assertImage(content, size: CGSize(width: 390, height: 400), testName: #function)
    }

    private func section(_ view: some View, height: CGFloat, testName: String = #function) async throws {
        try await assertImage(view.padding(16).background(Color(.systemBackground)), size: CGSize(width: 390, height: height), testName: testName)
    }

    private func chart(_ metric: ChartMetric, selection: ChartSelectionState = ChartSelectionState(), testName: String = #function) async throws {
        let streams = try ActivityStreams.decode(Self.golden("activity_streams_long"))
        let view = MetricChartSection(
            streams: streams,
            metrics: ActivityDetailFormat.chartMetrics(streams),
            metric: metric,
            running: false,
            selection: selection
        )
        try await section(view, height: 280, testName: testName)
    }

    @Test("speed chart")
    func speedChart() async throws {
        try await chart(.speed)
    }

    @Test("cadence chart")
    func cadenceChart() async throws {
        try await chart(.cadence)
    }

    @Test("power chart")
    func powerChart() async throws {
        try await chart(.power)
    }

    @Test("heart-rate chart")
    func heartRateChart() async throws {
        try await chart(.heartRate)
    }

    @Test("chart with a scrubbed moment and a highlighted range")
    func chartSelection() async throws {
        try await chart(.speed, selection: ChartSelectionState(scrubIndex: 600, highlightedRange: 100...300))
    }

    @Test("a single series shows its name instead of a picker")
    func singleSeriesChart() async throws {
        let streams = ActivityStreams(
            elapsedS: [0, 60, 120, 180], distance: [0, 1, 2, 3], coordinate: [nil, nil, nil, nil],
            altitude: [nil, nil, nil, nil], speed: [5, 7, 6, 8], cadence: [nil, nil, nil, nil],
            power: [nil, nil, nil, nil], heartRate: [nil, nil, nil, nil]
        )
        let view = MetricChartSection(streams: streams, metrics: [.speed], metric: .speed, running: false)
        try await section(view, height: 280)
    }

    @Test("effort score with its band")
    func effortScore() async throws {
        let view = EffortScoreSection(score: .init(value: 87.5, band: "harder", source: "heart_rate"))
        try await section(view, height: 80)
    }

    @Test("heart-rate zones")
    func heartRateZones() async throws {
        let detail = try ActivityDetail.decode(Self.golden("activity_show"))
        let rows = ActivityDetailFormat.zoneRows(heartRate: try #require(detail.heartRateZones))
        try await section(ZonesSection(kind: .heartRate, rows: rows), height: 260)
    }

    @Test("power zones")
    func powerZones() async throws {
        let detail = try ActivityDetail.decode(Self.golden("activity_show"))
        let rows = ActivityDetailFormat.zoneRows(power: try #require(detail.powerZones))
        try await section(ZonesSection(kind: .power, rows: rows), height: 320)
    }

    @Test("max HR and FTP hints")
    func zoneHints() async throws {
        let view = VStack(spacing: 16) {
            ZoneSettingsHint(kind: .heartRate)
            ZoneSettingsHint(kind: .power)
        }
        try await section(view, height: 140)
    }

    @Test("best efforts with a Retiré row, and segment efforts")
    func efforts() async throws {
        let detail = try ActivityDetail.decode(Self.golden("activity_show"))
        let view = VStack(spacing: 16) {
            BestEffortsSection(efforts: detail.bestEfforts, running: false, isHighlighted: { $0.startS == 5 })
            SegmentEffortsSection(efforts: detail.segmentEfforts, canCreate: true)
        }
        try await section(view, height: 300)
    }

    @Test("no segment effort yet")
    func noSegmentEfforts() async throws {
        try await section(SegmentEffortsSection(efforts: [], canCreate: true), height: 80)
    }

    private func toolbar(shareURL: URL?, visibility: ActivityVisibility, testName: String = #function) async throws {
        let view = ActivityDetailNavButtons(shareURL: shareURL, visibility: visibility)
            .frame(maxWidth: .infinity, alignment: .trailing)
        try await section(view, height: 60, testName: testName)
    }

    @Test("a shareable activity has a share button")
    func shareButton() async throws {
        try await toolbar(shareURL: URL(string: "https://velo.example/a/token"), visibility: .shareable)
    }

    @Test("a private activity has no share button")
    func noShareButton() async throws {
        try await toolbar(shareURL: nil, visibility: .private)
    }

    /// Real map pixels: the live map's layers on a local, network-free style.
    @Test("map snapshot is stable over 5 renders")
    func mapPixels() async throws {
        let streams = try ActivityStreams.decode(Self.golden("activity_streams_long"))
        var map = try #require(ActivityMapModel(
            track: ActivityDetail.Track(coordinates: streams.coordinate.compactMap { $0 }),
            streams: streams
        ))
        map.highlight(100...300)
        map.scrub(to: 600)

        let size = CGSize(width: 390, height: 260)
        for _ in 1...5 {
            let image = try await ActivityMapSnapshot.render(map, base: Self.fixtureStyle, size: size, accent: MapConfig.fallbackAccent)
            let view = UIImageView(image: image)
            view.frame = CGRect(origin: .zero, size: size)
            ImageSnapshots.assert(view, size: size, named: "track")
        }
    }

    /// A background-only style: no tiles, glyphs or network.
    private static let fixtureStyle: [String: Any] = [
        "version": 8,
        "name": "fixture",
        "sources": [String: Any](),
        "layers": [["id": "background", "type": "background", "paint": ["background-color": "#eef1f3"]]],
    ]
}

private struct MapPlaceholder: View {
    var body: some View {
        Rectangle()
            .fill(Color(.secondarySystemBackground))
            .overlay(Text("Carte").foregroundStyle(.secondary))
    }
}
