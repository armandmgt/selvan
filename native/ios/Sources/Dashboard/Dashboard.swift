import Foundation
import Observation
import UIKit

/// The root page as JSON (SI units, no labels: see docs/native-json-api.md).
struct Dashboard: Decodable, Equatable, Sendable {
    struct Period: Decodable, Equatable, Sendable {
        let key: String
        /// Metres.
        let distance: Double
        /// Seconds.
        let movingTime: Int
        /// Metres.
        let elevationGain: Double
        let count: Int
        /// Against the previous period at the same point; `nil` when either is empty.
        let deltaPct: Int?
        let activeCount: Int
        /// Oldest first; the last one is the current bucket.
        let buckets: [Bucket]
    }

    struct Bucket: Decodable, Equatable, Sendable {
        /// `2026-01-12`.
        let start: String
        /// Metres.
        let distance: Double
    }

    struct AwaitingName: Decodable, Equatable, Identifiable, Sendable {
        let id: Int
        let sport: String
        let startTime: Date
        /// Metres.
        let distance: Double?
    }

    struct OverdueComponent: Decodable, Equatable, Identifiable, Sendable {
        let id: Int
        let kind: String
        let nickname: String?
        let gearId: Int
        let gearName: String
        /// Distance since installed over the service interval, so above 1.
        let progress: Double
        let serviceIntervalKm: Int
    }

    /// A category is `nil` without any activity in it.
    struct Records: Decodable, Equatable, Sendable {
        let cycling: RecordSet?
        let running: RecordSet?
    }

    struct RecordSet: Decodable, Equatable, Sendable {
        let longestDistance: Record?
        let mostElevation: Record?
        let fastestSpeed: Record?
    }

    struct Record: Decodable, Equatable, Sendable {
        let activityId: Int
        let activityName: String
        /// Metres, or metres per second.
        let value: Double
    }

    let periods: [Period]
    var awaitingName: [AwaitingName]
    let overdueComponents: [OverdueComponent]
    let records: Records
    var recent: [ActivitySummary]

    func period(_ key: PeriodKey) -> Period? {
        periods.first { $0.key == key.rawValue }
    }

    static func decode(_ data: Data) throws -> Dashboard {
        try JSONDecoder.api.decode(Dashboard.self, from: data)
    }
}

enum PeriodKey: String, CaseIterable, Identifiable {
    case week
    case month
    case year
    case all

    var id: Self { self }

    var label: String {
        switch self {
        case .week: "Semaine"
        case .month: "Mois"
        case .year: "Année"
        case .all: "Tout"
        }
    }
}

/// `GET /notifications.json`: what the Tableau de bord badge counts.
struct NotificationCounts: Decodable, Equatable, Sendable {
    let awaitingName: Int
    let componentsOverdue: Int

    var total: Int { awaitingName + componentsOverdue }

    static func decode(_ data: Data) throws -> NotificationCounts {
        try JSONDecoder.api.decode(NotificationCounts.self, from: data)
    }
}

protocol NotificationsFetching: Sendable {
    func notificationCounts() async throws -> NotificationCounts
}

protocol DashboardAPI: NotificationsFetching {
    func dashboard() async throws -> Dashboard
    /// The name as saved.
    func nameActivity(_ id: Int, _ name: String) async throws -> String
}

extension APIClient: DashboardAPI {
    func dashboard() async throws -> Dashboard {
        // The root route takes no `.json` extension: the Accept header picks the format.
        try Dashboard.decode(await okData("/"))
    }

    func notificationCounts() async throws -> NotificationCounts {
        try NotificationCounts.decode(await okData("notifications.json"))
    }

    func nameActivity(_ id: Int, _ name: String) async throws -> String {
        struct Saved: Decodable { let name: String }
        let data = try await write("activities/\(id).json", method: "PATCH", body: ["activity": ["name": name]])
        return try JSONDecoder.api.decode(Saved.self, from: data).name
    }
}

@MainActor
protocol BadgeRefetching {
    func refetch()
}

/// Keeps the Tableau de bord tab's badge current from the API: on app
/// foreground, and whenever a native tab root refetches. Hotwire pages set the
/// same count over the bridge. A failed fetch keeps the last count.
@MainActor
final class NotificationBadge: BadgeRefetching {
    private let api: NotificationsFetching
    private let tabs: AppTabsModel
    private var task: Task<Void, Never>?

    init(api: NotificationsFetching, tabs: AppTabsModel, center: NotificationCenter = .default) {
        self.api = api
        self.tabs = tabs
        center.addObserver(self, selector: #selector(enteredForeground), name: UIApplication.willEnterForegroundNotification, object: nil)
    }

    /// The latest call wins: a count fetched before an activity was named is stale.
    func refetch() {
        task?.cancel()
        task = Task { [api, tabs] in
            guard let counts = try? await api.notificationCounts(), !Task.isCancelled else { return }
            tabs.notificationCount = counts.total
        }
    }

    /// Waits for the fetch in flight. For tests.
    func settle() async {
        await task?.value
    }

    @objc private func enteredForeground() {
        refetch()
    }
}

/// The Tableau de bord screen model, with the same refetch triggers as
/// `ActivitiesListModel`. Every refetch also refetches the tab badge.
@MainActor
@Observable
final class DashboardModel {
    enum Phase: Equatable {
        case loading
        case content
        case error
    }

    /// One "sortie à nommer" row's inline form.
    struct Naming: Equatable {
        var draft = ""
        var saving = false
        var error: String?
    }

    private(set) var phase: Phase = .loading
    private(set) var dashboard: Dashboard?
    private(set) var period: PeriodKey = .week
    private(set) var namings: [Int: Naming] = [:]
    /// Bumped on each tab reselect; the view scrolls to the top when it changes.
    private(set) var scrollToTopRequests = 0

    @ObservationIgnored private let api: DashboardAPI
    @ObservationIgnored private let router: NativeRouter
    @ObservationIgnored private let badge: BadgeRefetching
    @ObservationIgnored private var isVisible = false
    @ObservationIgnored private var refetchTask: Task<Void, Never>?
    @ObservationIgnored private var saveTasks: [Int: Task<Void, Never>] = [:]
    /// Keeps a fetch that started before a save from bringing its row back.
    @ObservationIgnored private var namedIDs: Set<Int> = []

    init(api: DashboardAPI, router: NativeRouter, badge: BadgeRefetching) {
        self.api = api
        self.router = router
        self.badge = badge
    }

    func appeared() {
        isVisible = true
        refetch()
    }

    func disappeared() {
        isVisible = false
    }

    func enteredForeground() {
        if isVisible { refetch() }
    }

    func tabReselected() {
        scrollToTopRequests += 1
        refetch()
    }

    func retry() {
        refetch()
    }

    /// Awaited by SwiftUI's `refreshable`, so the pull indicator stays until the fetch lands.
    func pulledToRefresh() async {
        refetch()
        await refetchTask?.value
    }

    func periodPicked(_ period: PeriodKey) {
        self.period = period
    }

    func naming(_ id: Int) -> Naming {
        namings[id] ?? Naming()
    }

    func draftChanged(_ id: Int, _ draft: String) {
        namings[id] = Naming(draft: draft, saving: naming(id).saving)
    }

    func saveName(_ id: Int) {
        var naming = naming(id)
        guard !naming.saving else { return }
        naming.saving = true
        naming.error = nil
        namings[id] = naming

        let name = naming.draft.trimmingCharacters(in: .whitespacesAndNewlines)
        saveTasks[id] = Task {
            do {
                let saved = try await api.nameActivity(id, name)
                namedIDs.insert(id)
                namings[id] = nil
                dashboard?.awaitingName.removeAll { $0.id == id }
                if let index = dashboard?.recent.firstIndex(where: { $0.id == id }) {
                    dashboard?.recent[index].name = saved
                }
                badge.refetch()
            } catch {
                namings[id] = Naming(draft: self.naming(id).draft, error: DashboardFormat.namingError(error))
            }
            saveTasks[id] = nil
        }
    }

    func componentTapped(_ component: Dashboard.OverdueComponent) {
        router.route("/gears/\(component.gearId)")
    }

    func activityTapped(_ id: Int) {
        router.route("/activities/\(id)")
    }

    func allRecordsTapped() {
        router.route("/records")
    }

    /// Waits for the fetch and saves in flight. For tests.
    func settle() async {
        await refetchTask?.value
        for task in saveTasks.values { await task.value }
    }

    private func refetch() {
        guard refetchTask == nil else { return }
        if dashboard == nil { phase = .loading }
        badge.refetch()
        refetchTask = Task {
            do {
                var fresh = try await api.dashboard()
                fresh.awaitingName.removeAll { namedIDs.contains($0.id) }
                dashboard = fresh
                phase = .content
            } catch {
                if dashboard == nil { phase = .error }
            }
            refetchTask = nil
        }
    }
}

struct DashboardBar: Equatable {
    enum State: Equatable {
        case empty
        case active
        case current
    }

    /// 0 to 1, as a share of the chart's height.
    let height: Double
    let state: State
}

struct PeriodLabels: Equatable {
    let hero: String
    let active: String
    /// How many buckets `active` is out of; `nil` on Tout, which counts activities.
    let total: Int?
    let chart: String
    let rangeStart: String
    let rangeEnd: String
}

struct RecordRow: Equatable, Identifiable {
    let label: String
    let value: String
    let activityID: Int

    var id: String { label }
}

/// The dashboard's labels and figures, matching the web's `ActivityFeedsHelper`.
enum DashboardFormat {
    /// Keeps an empty or tiny bucket visible.
    static let minimumBarHeight = 0.06

    static func bars(_ buckets: [Dashboard.Bucket]) -> [DashboardBar] {
        let tallest = buckets.map(\.distance).max() ?? 0
        return buckets.enumerated().map { index, bucket in
            guard bucket.distance > 0 else { return DashboardBar(height: minimumBarHeight, state: .empty) }
            return DashboardBar(
                height: max(bucket.distance / tallest, minimumBarHeight),
                state: index == buckets.count - 1 ? .current : .active
            )
        }
    }

    static func labels(_ key: PeriodKey, buckets: [Dashboard.Bucket]) -> PeriodLabels {
        let count = buckets.count
        let firstYear = String(buckets.first?.start.prefix(4) ?? "")
        let lastYear = String(buckets.last?.start.prefix(4) ?? "")
        switch key {
        case .week:
            return PeriodLabels(
                hero: "Distance · cette semaine", active: "semaines actives", total: count,
                chart: "\(count) dernières semaines", rangeStart: "il y a \(count) sem.", rangeEnd: "cette sem."
            )
        case .month:
            return PeriodLabels(
                hero: "Distance · ce mois-ci", active: "mois actifs", total: count,
                chart: "\(count) derniers mois", rangeStart: "il y a \(count) mois", rangeEnd: "ce mois"
            )
        case .year:
            return PeriodLabels(
                hero: "Distance · cette année", active: "années actives", total: count,
                chart: "\(count) dernières années", rangeStart: firstYear, rangeEnd: lastYear
            )
        case .all:
            return PeriodLabels(
                hero: "Distance · depuis le début", active: "sorties au total", total: nil,
                chart: "par année", rangeStart: firstYear, rangeEnd: lastYear
            )
        }
    }

    static func grouped(_ value: Int) -> String {
        value.formatted(.number.locale(Locale(identifier: "fr_FR")))
    }

    static func kilometers(_ meters: Double) -> String {
        grouped(Int((meters / 1000).rounded()))
    }

    /// `5h07`, then whole hours (`30 h`) from a day up.
    static func hours(_ seconds: Int) -> String {
        guard seconds > 0 else { return "0h" }
        let hours = seconds / 3600
        return hours < 24 ? String(format: "%dh%02d", hours, seconds % 3600 / 60) : "\(hours) h"
    }

    /// `10 janv. 2026 · 42,5 km`.
    static func awaitingName(_ row: Dashboard.AwaitingName, timeZone: TimeZone = .current) -> String {
        [ActivityFormat.date(row.startTime, timeZone: timeZone), ActivityFormat.distance(row.distance)]
            .compactMap { $0 }
            .joined(separator: " · ")
    }

    /// `Chaîne — 130 / 100 km`.
    static func component(_ component: Dashboard.OverdueComponent) -> String {
        let distance = Int((component.progress * Double(component.serviceIntervalKm)).rounded())
        return "\(componentName(component)) — \(grouped(distance)) / \(grouped(component.serviceIntervalKm)) km"
    }

    static func records(_ set: Dashboard.RecordSet, showsElevation: Bool) -> [RecordRow] {
        var rows: [RecordRow] = []
        if let record = set.longestDistance {
            rows.append(RecordRow(label: "Plus longue distance", value: "\(kilometers(record.value)) km", activityID: record.activityId))
        }
        if showsElevation, let record = set.mostElevation {
            rows.append(RecordRow(label: "Dénivelé max", value: "\(grouped(Int(record.value))) m", activityID: record.activityId))
        }
        if let record = set.fastestSpeed, let speed = ActivityDetailFormat.speed(record.value) {
            rows.append(RecordRow(label: "Vitesse max", value: speed, activityID: record.activityId))
        }
        return rows
    }

    /// Why a name wasn't saved: the 422's `fields.name` when it's one we word
    /// ourselves, else the server's message.
    static func namingError(_ error: Error) -> String {
        let error = error as? APIRequestError
        if error?.fields["name"]?.contains("blank") == true { return "Le nom ne peut pas être vide." }
        return error?.message ?? ActivityDetailModel.genericActionError
    }

    /// The web's `gear_component.kind.*`; only a custom component goes by its nickname.
    private static func componentName(_ component: Dashboard.OverdueComponent) -> String {
        switch component.kind {
        case "chain": "Chaîne"
        case "cassette": "Cassette"
        case "tires": "Pneus"
        case "brake_pads": "Plaquettes de frein"
        case "drivetrain": "Transmission"
        default: component.nickname ?? "Autre"
        }
    }
}

/// Whether `/` opens the native dashboard. Debug builds only: the served path
/// configuration keeps the web dashboard until both platforms go live (#78).
enum NativeDashboardSwitch {
    /// The launch argument / user default that turns the screen on.
    static let defaultsKey = "nativeDashboard"

    static func opens(_ url: URL, enabled: Bool) -> Bool {
        enabled && ["", "/"].contains(url.path)
    }
}
