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
        try await assertScreen("activity_show", height: 1120)
    }

    @Test("no GPS: no map")
    func noGPS() async throws {
        try await assertScreen("activity_show_no_gps", height: 900)
    }

    @Test("no sensors: speeds only")
    func noSensors() async throws {
        try await assertScreen("activity_show_no_sensors", height: 780)
    }

    @Test("error")
    func error() async throws {
        let content = ActivityDetailContent(phase: .error, detail: nil, streams: nil, map: nil) { _ in MapPlaceholder() }
        try await assertImage(content, size: CGSize(width: 390, height: 400), testName: #function)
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
