import SwiftUI
import Testing
import UIKit
@testable import Selvan

private struct NoNetworkPlannerAPI: PlannerAPI {
    func preview(sport: String, waypoints: [LngLat]) async throws -> PlannerPreview { throw CancellationError() }
    func plannedRoute(_ id: Int) async throws -> PlannerDocument { throw CancellationError() }
    func save(_ draft: PlannerDraft, routeID: Int?) async throws -> PlannerSaved { throw CancellationError() }
    func saveAsNew(_ draft: PlannerDraft, from routeID: Int) async throws -> PlannerSaved { throw CancellationError() }
    func importGPX(_ file: Data, filename: String) async throws -> PlannerImport { throw CancellationError() }
}

/// The sheet at each detent, opened on the `planned_route_show` golden.
@Suite("Planner sheet snapshots")
@MainActor
struct PlannerSheetSnapshotTests {
    private static let accent = Color(uiColor: MapConfig.fallbackAccent)

    /// An iPhone 17 in portrait: 874 pt tall, 62 pt status bar, 34 pt home indicator.
    private static func heights(_ detent: PlannerDetent) -> CGFloat {
        detent.height(in: 874, topInset: 62, bottomInset: 34)
    }

    private static func openedModel() throws -> PlannerModel {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .appending(path: "../../../../test/fixtures/api/planned_route_show.json")
            .standardized
        let model = PlannerModel(api: NoNetworkPlannerAPI())
        model.open(try PlannerDocument.decode(Data(contentsOf: url)))
        return model
    }

    private func assertSheet(_ model: PlannerModel, _ detent: PlannerDetent, testName: String = #function) async throws {
        let height = Self.heights(detent)
        let sheet = PlannerSheet(model: model, detent: .constant(detent), heights: Self.heights, accent: Self.accent, onSaved: { _ in })
        let size = CGSize(width: 390, height: height)
        let scene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(origin: .zero, size: size)
        let host = UIHostingController(rootView: sheet)
        host.safeAreaRegions = []
        window.rootViewController = host
        window.makeKeyAndVisible()
        defer {
            window.isHidden = true
            window.rootViewController = nil
        }
        host.view.layoutIfNeeded()
        try await Task.sleep(for: .milliseconds(200))
        ImageSnapshots.assertGlass(host.view, size: size, testName: testName)
    }

    @Test("peek: distance, D+ and Enregistrer")
    func peek() async throws {
        try await assertSheet(Self.openedModel(), .peek)
    }

    @Test("peek with nothing placed: the long-press hint, Enregistrer disabled")
    func peekEmpty() async throws {
        try await assertSheet(PlannerModel(api: NoNetworkPlannerAPI()), .peek)
    }

    @Test("medium: name, sport, profile and GPX import")
    func medium() async throws {
        try await assertSheet(Self.openedModel(), .medium)
    }

    @Test("large")
    func large() async throws {
        try await assertSheet(Self.openedModel(), .large)
    }

    @Test("Enregistrer without a name asks for one")
    func nameMissing() async throws {
        let model = try Self.openedModel()
        model.name = ""
        _ = await model.save()
        try await assertSheet(model, .medium)
    }
}

@Suite("Planner sheet detents")
struct PlannerDetentTests {
    private func heights(_ detent: PlannerDetent) -> CGFloat {
        detent.height(in: 874, topInset: 62, bottomInset: 34)
    }

    @Test("peek clears the home indicator, medium is half, large stops below the status bar")
    func heights() {
        #expect(heights(.peek) == 164)
        #expect(heights(.medium) == 437)
        #expect(heights(.large) == 800)
    }

    @Test("a release snaps to the nearest detent, a flick carries it further")
    func snapping() {
        #expect(PlannerDetent.nearest(to: 200, velocity: 0, heights: heights) == .peek)
        #expect(PlannerDetent.nearest(to: 420, velocity: 0, heights: heights) == .medium)
        #expect(PlannerDetent.nearest(to: 700, velocity: 0, heights: heights) == .large)
        #expect(PlannerDetent.nearest(to: 300, velocity: -2000, heights: heights) == .medium)
        #expect(PlannerDetent.nearest(to: 420, velocity: 2000, heights: heights) == .peek)
    }
}
