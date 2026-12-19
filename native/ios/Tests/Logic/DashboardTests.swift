import Foundation
import Testing
import UIKit

private func golden(_ name: String) throws -> Data {
    let url = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .appending(path: "../../../../test/fixtures/api/\(name).json")
        .standardized
    return try Data(contentsOf: url)
}

private let paris = TimeZone(identifier: "Europe/Paris")!

@Suite("Dashboard decoding")
struct DashboardDecodingTests {
    @Test("decodes the full dashboard golden")
    func full() throws {
        let dashboard = try Dashboard.decode(golden("dashboard_show"))

        #expect(dashboard.periods.map(\.key) == ["week", "month", "year", "all"])
        let week = try #require(dashboard.period(.week))
        #expect(week.distance == 45_000)
        #expect(week.movingTime == 7200)
        #expect(week.elevationGain == 400)
        #expect(week.count == 2)
        #expect(week.deltaPct == 350)
        #expect(week.activeCount == 2)
        #expect(week.buckets.count == 12)
        #expect(week.buckets.last == Dashboard.Bucket(start: "2026-01-12", distance: 45_000))
        #expect(dashboard.period(.month)?.deltaPct == nil)

        #expect(dashboard.awaitingName == [Dashboard.AwaitingName(
            id: 9000013, sport: "bike",
            startTime: ISO8601DateFormatter().date(from: "2026-01-14T08:00:00Z")!, distance: 5000
        )])
        #expect(dashboard.overdueComponents == [Dashboard.OverdueComponent(
            id: 9000003, kind: "chain", nickname: nil, gearId: 9000002, gearName: "Bike",
            progress: 1.3, serviceIntervalKm: 100
        )])
        #expect(dashboard.records.cycling?.longestDistance == Dashboard.Record(
            activityId: 9000012, activityName: "Last year ride", value: 90_000
        ))
        #expect(dashboard.records.running?.fastestSpeed?.value == 4)
        #expect(dashboard.recent.map(\.id) == [9000010, 9000013, 9000011, 9000012])
    }

    @Test("decodes the empty golden")
    func empty() throws {
        let dashboard = try Dashboard.decode(golden("dashboard_show_empty"))

        #expect(dashboard.periods.count == 4)
        #expect(dashboard.period(.week)?.distance == 0)
        #expect(dashboard.awaitingName.isEmpty)
        #expect(dashboard.overdueComponents.isEmpty)
        #expect(dashboard.records == Dashboard.Records(cycling: nil, running: nil))
        #expect(dashboard.recent.isEmpty)
    }

    @Test("decodes the badge counts golden")
    func notifications() throws {
        let counts = try NotificationCounts.decode(golden("notifications_show"))

        #expect(counts == NotificationCounts(awaitingName: 1, componentsOverdue: 1))
        #expect(counts.total == 2)
    }

    @Test("the error envelope's fields are read, when there are any")
    func errorFields() {
        let invalid = Data(#"{"error":{"code":"validation_failed","message":"Non valide.","fields":{"name":["blank"]}}}"#.utf8)
        let missing = Data(#"{"error":{"code":"not_found","message":"Introuvable."}}"#.utf8)

        #expect(APIRequestError(status: 422, body: invalid)
            == APIRequestError(status: 422, message: "Non valide.", fields: ["name": ["blank"]]))
        #expect(APIRequestError(status: 404, body: missing) == APIRequestError(status: 404, message: "Introuvable."))
        #expect(APIRequestError(status: 502, body: Data("<html>".utf8)) == APIRequestError(status: 502, message: nil))
    }
}

@Suite("DashboardFormat")
struct DashboardFormatTests {
    private func bars(_ distances: Double...) -> [DashboardBar] {
        DashboardFormat.bars(distances.map { Dashboard.Bucket(start: "2026-01-01", distance: $0) })
    }

    @Test("bars scale to the tallest bucket and highlight the current one")
    func barsNormalise() {
        #expect(bars(0, 10_000, 40_000) == [
            DashboardBar(height: 0.06, state: .empty),
            DashboardBar(height: 0.25, state: .active),
            DashboardBar(height: 1, state: .current),
        ])
    }

    @Test("a tiny bucket keeps the 6% stub")
    func barsMinimum() {
        #expect(bars(10, 100_000).first == DashboardBar(height: 0.06, state: .active))
    }

    @Test("an empty current bucket is a neutral stub")
    func barsEmptyCurrent() {
        #expect(bars(5000, 0).last == DashboardBar(height: 0.06, state: .empty))
    }

    @Test("no distance at all draws only stubs")
    func barsAllEmpty() {
        #expect(bars(0, 0) == Array(repeating: DashboardBar(height: 0.06, state: .empty), count: 2))
        #expect(bars().isEmpty)
    }

    @Test("period labels come from the key and the bucket starts")
    func labels() throws {
        let dashboard = try Dashboard.decode(golden("dashboard_show"))
        func labels(_ key: PeriodKey) throws -> PeriodLabels {
            DashboardFormat.labels(key, buckets: try #require(dashboard.period(key)).buckets)
        }

        #expect(try labels(.week) == PeriodLabels(
            hero: "Distance · cette semaine", active: "semaines actives", total: 12,
            chart: "12 dernières semaines", rangeStart: "il y a 12 sem.", rangeEnd: "cette sem."
        ))
        #expect(try labels(.month) == PeriodLabels(
            hero: "Distance · ce mois-ci", active: "mois actifs", total: 12,
            chart: "12 derniers mois", rangeStart: "il y a 12 mois", rangeEnd: "ce mois"
        ))
        #expect(try labels(.year) == PeriodLabels(
            hero: "Distance · cette année", active: "années actives", total: 5,
            chart: "5 dernières années", rangeStart: "2022", rangeEnd: "2026"
        ))
        #expect(try labels(.all) == PeriodLabels(
            hero: "Distance · depuis le début", active: "sorties au total", total: nil,
            chart: "par année", rangeStart: "2025", rangeEnd: "2026"
        ))
    }

    @Test("totals are rounded and grouped by thousands")
    func totals() {
        #expect(DashboardFormat.kilometers(144_600) == "145")
        #expect(DashboardFormat.grouped(12_345) == "12\u{202F}345")
    }

    @Test("time reads in hours and minutes, then whole hours from a day up")
    func hours() {
        #expect(DashboardFormat.hours(0) == "0h")
        #expect(DashboardFormat.hours(7200) == "2h00")
        #expect(DashboardFormat.hours(5 * 3600 + 7 * 60) == "5h07")
        #expect(DashboardFormat.hours(30 * 3600) == "30 h")
    }

    @Test("a row to name shows its day in the given zone and its distance")
    func awaitingName() {
        let start = ISO8601DateFormatter().date(from: "2026-01-09T23:30:00Z")!
        let row = Dashboard.AwaitingName(id: 1, sport: "bike", startTime: start, distance: 42_500)
        let noDistance = Dashboard.AwaitingName(id: 1, sport: "bike", startTime: start, distance: nil)

        #expect(DashboardFormat.awaitingName(row, timeZone: paris) == "10 janv. 2026 · 42,5 km")
        #expect(DashboardFormat.awaitingName(noDistance, timeZone: TimeZone(identifier: "UTC")!) == "9 janv. 2026")
    }

    @Test("an overdue component reads as its name and kilometres against the interval")
    func component() {
        func label(_ kind: String, nickname: String? = nil) -> String {
            DashboardFormat.component(Dashboard.OverdueComponent(
                id: 1, kind: kind, nickname: nickname, gearId: 2, gearName: "Gravel", progress: 1.3, serviceIntervalKm: 100
            ))
        }

        #expect(label("chain") == "Chaîne — 130 / 100 km")
        #expect(label("brake_pads", nickname: "avant") == "Plaquettes de frein — 130 / 100 km")
        #expect(label("custom", nickname: "Potence") == "Potence — 130 / 100 km")
    }

    @Test("running records omit elevation")
    func records() throws {
        let records = try Dashboard.decode(golden("dashboard_show")).records
        let cycling = DashboardFormat.records(try #require(records.cycling), showsElevation: true)
        let running = DashboardFormat.records(try #require(records.running), showsElevation: false)

        #expect(cycling == [
            RecordRow(label: "Plus longue distance", value: "90 km", activityID: 9000012),
            RecordRow(label: "Dénivelé max", value: "900 m", activityID: 9000012),
            RecordRow(label: "Vitesse max", value: "54,0 km/h", activityID: 9000012),
        ])
        #expect(running.map(\.label) == ["Plus longue distance", "Vitesse max"])
    }
}

@Suite("DashboardModel")
@MainActor
struct DashboardModelTests {
    private static let pendingID = 9000013

    private let api = FakeDashboardAPI()
    private let router = FakeRouter()
    private let badge = FakeBadge()
    private let model: DashboardModel

    init() throws {
        api.dashboardResult = .success(try Dashboard.decode(golden("dashboard_show")))
        model = DashboardModel(api: api, router: router, badge: badge)
    }

    private func loaded() async {
        model.appeared()
        await model.settle()
    }

    @Test("first appearance loads, on Semaine")
    func firstAppearance() async {
        #expect(model.phase == .loading)

        await loaded()

        #expect(model.phase == .content)
        #expect(model.period == .week)
        #expect(model.dashboard?.periods.count == 4)
        #expect(api.dashboardCalls == 1)
    }

    @Test("a failed first load shows the error state and retry loads")
    func errorThenRetry() async {
        let dashboard = api.dashboardResult
        api.dashboardResult = .failure(URLError(.notConnectedToInternet))
        await loaded()
        #expect(model.phase == .error)

        api.dashboardResult = dashboard
        model.retry()
        await model.settle()

        #expect(model.phase == .content)
    }

    @Test("a failed refetch keeps the dashboard on screen")
    func failedRefetch() async {
        await loaded()
        api.dashboardResult = .failure(URLError(.timedOut))

        await model.pulledToRefresh()

        #expect(model.phase == .content)
        #expect(model.dashboard != nil)
    }

    @Test("reappearing, pulling, reselecting the tab and foregrounding refetch, each with the badge")
    func refetchTriggers() async {
        await loaded()
        model.disappeared()
        model.appeared()
        await model.settle()
        #expect(api.dashboardCalls == 2)

        await model.pulledToRefresh()
        #expect(api.dashboardCalls == 3)

        model.tabReselected()
        await model.settle()
        #expect(api.dashboardCalls == 4)
        #expect(model.scrollToTopRequests == 1)

        model.enteredForeground()
        await model.settle()
        #expect(api.dashboardCalls == 5)

        #expect(badge.refetches == 5)
    }

    @Test("foregrounding fetches nothing while the screen is hidden")
    func foregroundWhileHidden() async {
        await loaded()
        model.disappeared()

        model.enteredForeground()
        await model.settle()

        #expect(api.dashboardCalls == 1)
    }

    @Test("picking a period switches locally")
    func pickPeriod() async {
        await loaded()

        model.periodPicked(.all)

        #expect(model.period == .all)
        #expect(api.dashboardCalls == 1)
    }

    @Test("naming: the row leaves, its recent card takes the name and the badge refetches, without a dashboard refetch")
    func namingSuccess() async {
        await loaded()
        model.draftChanged(Self.pendingID, "  Tour du lac ")

        model.saveName(Self.pendingID)
        #expect(model.naming(Self.pendingID).saving)
        await model.settle()

        #expect(api.named == [Naming(id: Self.pendingID, name: "Tour du lac")])
        #expect(model.dashboard?.awaitingName.isEmpty == true)
        #expect(model.dashboard?.recent.first { $0.id == Self.pendingID }?.name == "Tour du lac")
        #expect(badge.refetches == 2)
        #expect(api.dashboardCalls == 1)
    }

    @Test("a named row stays gone when a fetch started before the save lands after it")
    func namingRacesRefetch() async {
        await loaded()
        model.draftChanged(Self.pendingID, "Tour du lac")
        model.saveName(Self.pendingID)
        await model.settle()

        // The fake still answers with the row, as that older fetch would.
        await model.pulledToRefresh()

        #expect(model.dashboard?.awaitingName.isEmpty == true)
    }

    @Test("a 422 shows fields.name under the row and keeps it")
    func namingInvalid() async {
        await loaded()
        api.namingError = APIRequestError(status: 422, message: "Non valide.", fields: ["name": ["blank"]])

        model.saveName(Self.pendingID)
        await model.settle()

        #expect(model.dashboard?.awaitingName.count == 1)
        #expect(model.naming(Self.pendingID) == DashboardModel.Naming(error: "Le nom ne peut pas être vide."))
        #expect(badge.refetches == 1)

        model.draftChanged(Self.pendingID, "T")
        #expect(model.naming(Self.pendingID).error == nil)
    }

    @Test("an unknown field error shows the server's message, and a network failure the generic one")
    func namingOtherFailures() async {
        await loaded()
        api.namingError = APIRequestError(status: 422, message: "Non valide.", fields: ["name": ["too_long"]])
        model.saveName(Self.pendingID)
        await model.settle()
        #expect(model.naming(Self.pendingID).error == "Non valide.")

        api.namingError = URLError(.notConnectedToInternet)
        model.saveName(Self.pendingID)
        await model.settle()
        #expect(model.naming(Self.pendingID).error == ActivityDetailModel.genericActionError)
    }

    @Test("a save in flight is not sent twice")
    func namingNotSentTwice() async {
        await loaded()
        model.draftChanged(Self.pendingID, "Tour du lac")

        model.saveName(Self.pendingID)
        model.saveName(Self.pendingID)
        await model.settle()

        #expect(api.named.count == 1)
    }

    @Test("taps route through the router")
    func taps() async throws {
        await loaded()
        let dashboard = try #require(model.dashboard)

        model.componentTapped(dashboard.overdueComponents[0])
        model.activityTapped(dashboard.recent[0].id)
        model.allRecordsTapped()

        #expect(router.routed == ["/gears/9000002", "/activities/9000010", "/records"])
    }
}

@Suite("NotificationBadge")
@MainActor
struct NotificationBadgeTests {
    private let api = FakeDashboardAPI()
    private let tabs = AppTabsModel()
    private let center = NotificationCenter()
    private let badge: NotificationBadge

    init() {
        badge = NotificationBadge(api: api, tabs: tabs, center: center)
    }

    @Test("a refetch badges the tab with awaiting names plus overdue components")
    func refetch() async {
        api.countsResult = .success(NotificationCounts(awaitingName: 3, componentsOverdue: 4))

        badge.refetch()
        await badge.settle()

        #expect(tabs.badge(for: .dashboard) == 7)
    }

    @Test("the app coming to the foreground refetches")
    func foreground() async {
        #expect(api.countsCalls == 0)

        center.post(name: UIApplication.willEnterForegroundNotification, object: nil)
        await badge.settle()

        #expect(api.countsCalls == 1)
        #expect(tabs.notificationCount == 2)
    }

    @Test("a failed refetch keeps the last count")
    func failure() async {
        tabs.notificationCount = 5
        api.countsResult = .failure(URLError(.timedOut))

        badge.refetch()
        await badge.settle()

        #expect(tabs.notificationCount == 5)
    }
}

@Suite("NativeDashboardSwitch")
struct NativeDashboardSwitchTests {
    private let base = URL(string: "http://localhost:3000")!

    @Test("opens the root page only, when switched on")
    func root() {
        #expect(NativeDashboardSwitch.opens(base, enabled: true))
        #expect(NativeDashboardSwitch.opens(base.appending(path: "/"), enabled: true))
        #expect(!NativeDashboardSwitch.opens(base, enabled: false))
        #expect(!NativeDashboardSwitch.opens(base.appending(path: "activities"), enabled: true))
    }
}

// MARK: - Fakes

private struct Naming: Equatable {
    let id: Int
    let name: String
}

private final class FakeRouter: NativeRouter {
    var routed: [String] = []
    func route(_ path: String) { routed.append(path) }
    func pop() {}
}

final class FakeBadge: BadgeRefetching {
    private(set) var refetches = 0
    func refetch() { refetches += 1 }
}

@MainActor
private final class FakeDashboardAPI: DashboardAPI {
    var dashboardResult: Result<Dashboard, Error> = .failure(URLError(.unknown))
    var countsResult: Result<NotificationCounts, Error> = .success(NotificationCounts(awaitingName: 1, componentsOverdue: 1))
    var namingError: Error?
    private(set) var dashboardCalls = 0
    private(set) var countsCalls = 0
    private(set) var named: [Naming] = []

    func dashboard() async throws -> Dashboard {
        dashboardCalls += 1
        return try dashboardResult.get()
    }

    func notificationCounts() async throws -> NotificationCounts {
        countsCalls += 1
        return try countsResult.get()
    }

    func nameActivity(_ id: Int, _ name: String) async throws -> String {
        named.append(Naming(id: id, name: name))
        if let namingError { throw namingError }
        return name
    }
}
