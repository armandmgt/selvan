import SwiftUI
import Testing
import UIKit
@testable import Selvan

@Suite("Activités list snapshots")
@MainActor
struct ActivitiesListSnapshotTests {
    private static let size = CGSize(width: 390, height: 400)
    private static let paris = TimeZone(identifier: "Europe/Paris")!

    private static func activity(
        _ id: Int, _ name: String, sport: String, start: String, location: String?,
        distance: Double?, movingTime: Int, elevation: Double?
    ) -> ActivitySummary {
        ActivitySummary(
            id: id, name: name, sport: sport,
            startTime: ISO8601DateFormatter().date(from: start)!,
            location: location, distance: distance, movingTime: movingTime, totalElevationGain: elevation
        )
    }

    private static let rows = [
        activity(1, "Sortie du matin", sport: "bike", start: "2026-01-10T08:00:00Z", location: "Paris",
                 distance: 42_500.5, movingTime: 6_600, elevation: 320),
        activity(2, "Footing", sport: "run", start: "2026-01-08T17:30:00Z", location: "Lyon",
                 distance: 9_800, movingTime: 2_700, elevation: nil),
        activity(3, "Randonnée au-dessus du lac avec un nom bien trop long pour une ligne", sport: "hike",
                 start: "2026-01-03T09:00:00Z", location: nil, distance: nil, movingTime: 12_000, elevation: 850),
    ]

    private func assertImage(_ content: ActivitiesListContent, testName: String = #function) async throws {
        // SwiftUI lists render their rows only inside a window, after a run-loop turn.
        let scene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(origin: .zero, size: Self.size)
        let host = UIHostingController(rootView: content)
        window.rootViewController = host
        window.isHidden = false
        defer {
            window.isHidden = true
            window.rootViewController = nil
        }
        host.view.layoutIfNeeded()
        try await Task.sleep(for: .milliseconds(200))
        ImageSnapshots.assert(host.view, size: Self.size, testName: testName)
    }

    @Test("rows")
    func rows() async throws {
        try await assertImage(ActivitiesListContent(phase: .content, items: Self.rows, timeZone: Self.paris))
    }

    @Test("empty")
    func empty() async throws {
        try await assertImage(ActivitiesListContent(phase: .empty, items: []))
    }

    @Test("error")
    func error() async throws {
        try await assertImage(ActivitiesListContent(phase: .error, items: []))
    }
}
