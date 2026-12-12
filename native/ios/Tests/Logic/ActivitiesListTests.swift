import Foundation
import HotwireNative
import Testing

/// The Rails golden files (test/fixtures/api) are the contract; the decoder reads them as committed.
@Suite("ActivitiesPage decoding")
struct ActivitiesPageDecodingTests {
    private func golden(_ name: String) throws -> Data {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .appending(path: "../../../../test/fixtures/api/\(name).json")
            .standardized
        return try Data(contentsOf: url)
    }

    @Test("decodes the first page golden")
    func firstPage() throws {
        let page = try ActivitiesPage.decode(golden("activities_index_first_page"))

        #expect(page.activities.count == 2)
        let ride = try #require(page.activities.first)
        #expect(ride.id == 584175246)
        #expect(ride.name == "Sortie du matin")
        #expect(ride.sport == "bike")
        #expect(ride.startTime == ISO8601DateFormatter().date(from: "2026-01-10T08:00:00Z"))
        #expect(ride.location == "Paris")
        #expect(ride.distance == 42500.5)
        #expect(ride.movingTime == 6600)
        #expect(ride.totalElevationGain == 320.0)
        #expect(page.activities.last?.totalElevationGain == nil)
        #expect(page.nextPage == "WyIyMDI2LTAxLTA4VDE3OjMwOjAwLjAwMFoiLDg1Njk0MDQ0XQ")
    }

    @Test("decodes the following page golden as the last page")
    func followingPage() throws {
        let page = try ActivitiesPage.decode(golden("activities_index_following_page"))

        #expect(!page.activities.isEmpty)
        #expect(page.activities.last?.distance == nil)
        #expect(page.nextPage == nil)
    }

    @Test("decodes the empty golden")
    func empty() throws {
        let page = try ActivitiesPage.decode(golden("activities_index_empty"))

        #expect(page == ActivitiesPage(activities: [], nextPage: nil))
    }

    @Test("an offset timestamp is the same instant")
    func offsetTimestamp() throws {
        let json = try String(decoding: golden("activities_index_first_page"), as: UTF8.self)
            .replacingOccurrences(of: "2026-01-10T08:00:00Z", with: "2026-01-10T09:00:00+01:00")
        let ride = try #require(ActivitiesPage.decode(Data(json.utf8)).activities.first)

        #expect(ActivityFormat.subtitle(ride, timeZone: TimeZone(identifier: "Europe/Paris")!) == "Paris · 10 janv. 2026")
    }
}

@Suite("ActivityFormat")
struct ActivityFormatTests {
    private let paris = TimeZone(identifier: "Europe/Paris")!

    @Test("distance in km with a French decimal comma")
    func distance() {
        #expect(ActivityFormat.distance(42500.5) == "42,5 km")
        #expect(ActivityFormat.distance(nil) == nil)
    }

    @Test("duration reads in minutes below an hour, else hours and minutes")
    func duration() {
        #expect(ActivityFormat.duration(2700) == "45 min")
        #expect(ActivityFormat.duration(6600) == "1 h 50")
    }

    @Test("elevation is hidden when unknown or flat")
    func elevation() {
        #expect(ActivityFormat.elevation(320.4) == "320 m")
        #expect(ActivityFormat.elevation(0.4) == nil)
        #expect(ActivityFormat.elevation(nil) == nil)
    }

    @Test("the date is the instant's day in the given zone")
    func dateInZone() {
        let lateNight = ISO8601DateFormatter().date(from: "2026-01-09T23:30:00Z")!
        #expect(ActivityFormat.date(lateNight, timeZone: paris) == "10 janv. 2026")
        #expect(ActivityFormat.date(lateNight, timeZone: TimeZone(identifier: "UTC")!) == "9 janv. 2026")
    }

    @Test("the subtitle drops a blank location")
    func subtitleWithoutLocation() {
        let activity = ActivitiesListModelTests.activity(1, location: " ")
        #expect(ActivityFormat.subtitle(activity, timeZone: paris) == "10 janv. 2026")
    }
}

@Suite("ActivitiesListModel")
@MainActor
struct ActivitiesListModelTests {
    private let api = FakeActivitiesAPI()
    private let router = FakeRouter()
    private let model: ActivitiesListModel

    init() {
        model = ActivitiesListModel(api: api, router: router)
    }

    nonisolated static func activity(_ id: Int, location: String? = "Paris") -> ActivitySummary {
        ActivitySummary(
            id: id, name: "Sortie \(id)", sport: "bike",
            startTime: ISO8601DateFormatter().date(from: "2026-01-10T08:00:00Z")!,
            location: location, distance: 1000, movingTime: 600, totalElevationGain: nil
        )
    }

    private func page(_ ids: Int..., next: String? = nil) -> ActivitiesPage {
        ActivitiesPage(activities: ids.map { Self.activity($0) }, nextPage: next)
    }

    private var ids: [Int] { model.items.map(\.id) }

    /// Shows the list with `ids` loaded.
    private func loaded(_ ids: Int..., next: String? = nil) async {
        api.enqueue(.success(ActivitiesPage(activities: ids.map { Self.activity($0) }, nextPage: next)))
        model.appeared()
        await model.settle()
    }

    @Test("first appearance loads the first page")
    func firstAppearance() async {
        let gate = api.enqueueGate()
        model.appeared()
        #expect(model.phase == .loading)

        gate.complete(.success(page(1, 2, next: "c1")))
        await model.settle()

        #expect(api.cursors == [nil])
        #expect(model.phase == .content)
        #expect(ids == [1, 2])
    }

    @Test("an empty first page shows the empty state")
    func emptyState() async {
        await loaded()
        #expect(model.phase == .empty)
    }

    @Test("a failed first load shows the error state and retry loads")
    func errorThenRetry() async {
        api.enqueue(.failure(URLError(.notConnectedToInternet)))
        model.appeared()
        await model.settle()
        #expect(model.phase == .error)

        api.enqueue(.success(page(1)))
        model.retry()
        await model.settle()

        #expect(model.phase == .content)
        #expect(api.cursors.count == 2)
    }

    @Test("each appearance refetches the first page")
    func reappearing() async {
        await loaded(1, next: "c1")
        api.enqueue(.success(page(2, next: "c2")))
        model.loadMore()
        await model.settle()

        api.enqueue(.success(page(9, 1, next: "c9")))
        model.disappeared()
        model.appeared()
        await model.settle()

        #expect(api.cursors == [nil, "c1", nil])
        #expect(ids == [9, 1])
        #expect(model.nextPage == "c9")
    }

    @Test("the app coming to the foreground refetches while the screen shows")
    func foregroundWhileVisible() async {
        await loaded(1)
        api.enqueue(.success(page(1, 2)))

        model.enteredForeground()
        await model.settle()

        #expect(api.cursors.count == 2)
        #expect(ids == [1, 2])
    }

    @Test("the app coming to the foreground fetches nothing while the screen is hidden")
    func foregroundWhileHidden() async {
        await loaded(1)
        model.disappeared()

        model.enteredForeground()
        await model.settle()

        #expect(api.cursors.count == 1)
    }

    @Test("pull to refresh returns once the fresh page is in")
    func pullToRefresh() async {
        await loaded(1)
        api.enqueue(.success(page(1, 2)))

        await model.pulledToRefresh()

        #expect(ids == [1, 2])
    }

    @Test("re-tapping the tab scrolls to top and refetches")
    func tabReselected() async {
        await loaded(1)
        api.enqueue(.success(page(1, 2)))

        model.tabReselected()
        await model.settle()

        #expect(model.scrollToTopRequests == 1)
        #expect(api.cursors.count == 2)
        #expect(ids == [1, 2])
    }

    @Test("a refetch keeps the rows showing without a spinner")
    func refetchKeepsRows() async {
        await loaded(1)
        let gate = api.enqueueGate()

        model.appeared()
        #expect(model.phase == .content)

        gate.complete(.success(page(1, 2)))
        await model.settle()
        #expect(ids == [1, 2])
    }

    @Test("a failed refetch leaves the rows alone")
    func failedRefetch() async {
        await loaded(1)
        api.enqueue(.failure(URLError(.timedOut)))

        model.appeared()
        await model.settle()

        #expect(model.phase == .content)
        #expect(ids == [1])
    }

    @Test("refetches do not stack while one is in flight")
    func refetchesDoNotStack() async {
        let gate = api.enqueueGate()
        model.appeared()

        model.appeared()
        model.enteredForeground()
        model.tabReselected()
        model.retry()
        gate.complete(.success(page(1)))
        await model.settle()

        #expect(api.cursors == [nil])
    }

    @Test("scrolling appends the following page with its cursor")
    func paging() async {
        await loaded(1, 2, next: "c1")
        api.enqueue(.success(page(3, 2)))

        model.loadMore()
        await model.settle()

        #expect(api.cursors == [nil, "c1"])
        #expect(ids == [1, 2, 3])
        #expect(model.nextPage == nil)
    }

    @Test("no more fetching once the last page is in")
    func lastPage() async {
        await loaded(1)

        model.loadMore()
        await model.settle()

        #expect(api.cursors.count == 1)
    }

    @Test("a page already loading is not requested twice")
    func pageNotRequestedTwice() async {
        await loaded(1, next: "c1")
        let gate = api.enqueueGate()

        model.loadMore()
        model.loadMore()
        #expect(model.loadingMore)
        gate.complete(.success(page(2)))
        await model.settle()

        #expect(api.cursors == [nil, "c1"])
        #expect(!model.loadingMore)
    }

    @Test("a failed page keeps the rows and the cursor so scrolling retries")
    func failedPage() async {
        await loaded(1, next: "c1")
        api.enqueue(.failure(URLError(.timedOut)))

        model.loadMore()
        await model.settle()

        #expect(ids == [1])
        #expect(model.nextPage == "c1")
        #expect(!model.loadingMore)
    }

    @Test("a refetch cancels the paging fetch and drops its result")
    func refetchCancelsPaging() async {
        await loaded(1, next: "c1")
        let more = api.enqueueGate()
        model.loadMore()
        await api.waitForCalls(2)
        api.enqueue(.success(page(7)))

        model.appeared()
        more.complete(.success(page(2)))
        await model.settle()

        #expect(ids == [7])
        #expect(!model.loadingMore)
    }

    @Test("tapping a row routes the activity URL through the router")
    func rowTap() {
        model.rowTapped(Self.activity(42))

        #expect(router.routed == ["/activities/42"])
    }
}

@Suite("DebugPathOverrides")
struct DebugPathOverridesTests {
    private let served: PathProperties = ["context": "default", "tab": "activities"]

    @Test("off, the served properties pass through")
    func off() {
        #expect(DebugPathOverrides().properties(for: "/activities", served: served) == served)
    }

    @Test("on, /activities opens the native list and keeps the served properties")
    func on() {
        let properties = DebugPathOverrides(nativeActivities: true).properties(for: "/activities", served: served)

        #expect(properties["view_controller"] as? String == "activities_list")
        #expect(properties["tab"] as? String == "activities")
    }

    @Test("on, other activity URLs stay web pages", arguments: ["/activities/42", "/activities/new", "/"])
    func otherPaths(path: String) {
        let properties = DebugPathOverrides(nativeActivities: true).properties(for: path, served: served)

        #expect(properties["view_controller"] == nil)
    }
}

// MARK: - Fakes

private final class FakeRouter: NativeRouter {
    var routed: [String] = []
    func route(_ path: String) { routed.append(path) }
}

/// Scripted API: each call takes the next response, and gated ones stay in flight until completed.
private final class FakeActivitiesAPI: ActivitiesFetching, @unchecked Sendable {
    final class Gate: @unchecked Sendable {
        private var result: Result<ActivitiesPage, Error>?
        private var waiter: CheckedContinuation<ActivitiesPage, Error>?

        @MainActor func complete(_ result: Result<ActivitiesPage, Error>) {
            self.result = result
            waiter?.resume(with: result)
            waiter = nil
        }

        @MainActor var value: ActivitiesPage {
            get async throws {
                if let result { return try result.get() }
                return try await withCheckedThrowingContinuation { waiter = $0 }
            }
        }
    }

    @MainActor private(set) var cursors: [String?] = []
    @MainActor private var pending: [Gate] = []

    @MainActor func enqueue(_ result: Result<ActivitiesPage, Error>) {
        let gate = Gate()
        gate.complete(result)
        pending.append(gate)
    }

    @MainActor func enqueueGate() -> Gate {
        let gate = Gate()
        pending.append(gate)
        return gate
    }

    @MainActor func waitForCalls(_ count: Int) async {
        while cursors.count < count { await Task.yield() }
    }

    @MainActor func activitiesPage(_ cursor: String?) async throws -> ActivitiesPage {
        cursors.append(cursor)
        return try await pending.removeFirst().value
    }
}
