import SwiftUI
import Testing
import UIKit
@testable import Selvan

@Suite("Dashboard snapshots")
@MainActor
struct DashboardSnapshotTests {
    private func assertImage(
        _ golden: String, period: PeriodKey = .week, namings: [Int: DashboardModel.Naming] = [:],
        height: CGFloat, testName: String = #function
    ) async throws {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .appending(path: "../../../../test/fixtures/api/\(golden).json")
            .standardized
        let content = DashboardContent(
            phase: .content,
            dashboard: try Dashboard.decode(Data(contentsOf: url)),
            period: period,
            namings: namings,
            timeZone: TimeZone(identifier: "Europe/Paris")!
        )
        try await assertImage(content, height: height, testName: testName)
    }

    private func assertImage(_ content: DashboardContent, height: CGFloat, testName: String) async throws {
        let size = CGSize(width: 390, height: height)
        let scene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(origin: .zero, size: size)
        let host = UIHostingController(rootView: content)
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

    @Test("Semaine")
    func week() async throws {
        try await assertImage("dashboard_show", height: 1120)
    }

    @Test("Mois")
    func month() async throws {
        try await assertImage("dashboard_show", period: .month, height: 1120)
    }

    @Test("Année")
    func year() async throws {
        try await assertImage("dashboard_show", period: .year, height: 1120)
    }

    @Test("Tout, with the personal records")
    func all() async throws {
        try await assertImage("dashboard_show", period: .all, height: 1480)
    }

    @Test("no activities")
    func emptyUser() async throws {
        try await assertImage("dashboard_show_empty", height: 600)
    }

    @Test("a name the server refused")
    func nameRefused() async throws {
        try await assertImage(
            "dashboard_show", namings: [9000013: .init(error: "Le nom ne peut pas être vide.")], height: 1140
        )
    }

    @Test("error")
    func error() async throws {
        try await assertImage(DashboardContent(phase: .error, dashboard: nil), height: 400, testName: #function)
    }
}
