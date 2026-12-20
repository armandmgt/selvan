import Foundation
import Observation

/// One list row, as `GET /activities.json` serves it (SI units, see docs/native-json-api.md).
struct ActivitySummary: Decodable, Equatable, Identifiable, Sendable {
    let id: Int
    var name: String
    let sport: String
    let startTime: Date
    let location: String?
    /// Metres.
    let distance: Double?
    /// Seconds.
    let movingTime: Int
    /// Metres.
    let totalElevationGain: Double?
}

struct ActivitiesPage: Decodable, Equatable, Sendable {
    let activities: [ActivitySummary]
    /// Opaque keyset cursor for the following page; `nil` on the last one.
    let nextPage: String?

    static func decode(_ data: Data) throws -> ActivitiesPage {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(ActivitiesPage.self, from: data)
    }
}

/// The list endpoint. A fake in the screen model's tests, `APIClient` in the app.
protocol ActivitiesFetching: Sendable {
    /// The first page when `cursor` is `nil`, else the page the cursor points at.
    func activitiesPage(_ cursor: String?) async throws -> ActivitiesPage
}

struct HTTPStatusError: Error, Equatable {
    let status: Int
}

extension APIClient: ActivitiesFetching {
    func activitiesPage(_ cursor: String?) async throws -> ActivitiesPage {
        var request = request("activities.json")
        if let cursor, var components = URLComponents(url: request.url!, resolvingAgainstBaseURL: false) {
            components.queryItems = [URLQueryItem(name: "page", value: cursor)]
            request.url = components.url
        }
        let (data, response) = try await data(for: request)
        guard response.statusCode == 200 else { throw HTTPStatusError(status: response.statusCode) }
        return try ActivitiesPage.decode(data)
    }
}

/// The Activités list screen model. Every refetch trigger lives here, so the
/// lifecycle rules are unit-testable:
///
/// - `appeared()`: the screen is showing again (first show, back, modal
///   dismiss, tab switch). Refetches without a spinner over loaded rows.
/// - `enteredForeground()`: refetches only while the screen is showing.
/// - `pulledToRefresh()`, `tabReselected()` (also scrolls to top), `retry()`.
///
/// A refetch replaces the loaded pages with a fresh first page; if it fails while
/// rows are showing, the rows stay. Refetches don't stack: one in flight absorbs
/// the others, and it cancels a paging fetch (whose cursor it would invalidate).
/// Each one also refetches the tab badge.
@MainActor
@Observable
final class ActivitiesListModel {
    enum Phase: Equatable {
        case loading
        case content
        case empty
        case error
    }

    private(set) var phase: Phase = .loading
    private(set) var items: [ActivitySummary] = []
    private(set) var nextPage: String?
    private(set) var loadingMore = false
    /// Bumped on each tab reselect; the view scrolls to the top when it changes.
    private(set) var scrollToTopRequests = 0
    private(set) var isVisible = false

    @ObservationIgnored private let api: ActivitiesFetching
    @ObservationIgnored private let router: NativeRouter
    @ObservationIgnored private let badge: BadgeRefetching
    @ObservationIgnored private var refetchTask: Task<Void, Never>?
    @ObservationIgnored private var moreTask: Task<Void, Never>?

    init(api: ActivitiesFetching, router: NativeRouter, badge: BadgeRefetching) {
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

    /// Awaited by SwiftUI's `refreshable`, so the pull indicator stays until the page lands.
    func pulledToRefresh() async {
        refetch()
        await refetchTask?.value
    }

    func rowTapped(_ activity: ActivitySummary) {
        router.route("/activities/\(activity.id)")
    }

    /// Fetches the following page and appends it. A no-op on the last page or while fetching.
    func loadMore() {
        guard let cursor = nextPage, !loadingMore, refetchTask == nil else { return }
        loadingMore = true
        moreTask = Task {
            do {
                let page = try await api.activitiesPage(cursor)
                try Task.checkCancellation()
                let known = Set(items.map(\.id))
                items += page.activities.filter { !known.contains($0.id) }
                nextPage = page.nextPage
            } catch {
                // Keep the rows and the cursor: scrolling again retries.
            }
            // A refetch that cancelled this fetch has already reset both.
            guard !Task.isCancelled else { return }
            loadingMore = false
            moreTask = nil
        }
    }

    /// Waits for the fetches in flight. For tests.
    func settle() async {
        await refetchTask?.value
        await moreTask?.value
    }

    private func refetch() {
        guard refetchTask == nil else { return }
        moreTask?.cancel()
        moreTask = nil
        loadingMore = false
        if items.isEmpty { phase = .loading }
        badge.refetch()
        refetchTask = Task {
            do {
                let page = try await api.activitiesPage(nil)
                items = page.activities
                nextPage = page.nextPage
                phase = page.activities.isEmpty ? .empty : .content
            } catch {
                if items.isEmpty { phase = .error }
            }
            refetchTask = nil
        }
    }
}

/// Display formatting for list rows: the API carries SI units, the app writes the labels.
enum ActivityFormat {
    /// `42,5 km` from metres; `nil` when the activity has no distance.
    static func distance(_ meters: Double?) -> String? {
        guard let meters else { return nil }
        return (meters / 1000).formatted(.number.precision(.fractionLength(1)).locale(french)) + " km"
    }

    /// `1 h 50` from an hour up, else `45 min`.
    static func duration(_ seconds: Int) -> String {
        let minutes = max(seconds, 0) / 60
        return minutes >= 60 ? String(format: "%d h %02d", minutes / 60, minutes % 60) : "\(minutes) min"
    }

    /// `320 m` of climbing; `nil` when unknown or flat.
    static func elevation(_ meters: Double?) -> String? {
        guard let meters, meters >= 1 else { return nil }
        return "\(Int(meters.rounded())) m"
    }

    /// `10 janv. 2026`: the instant's day in `timeZone`, the device's by default.
    static func date(_ date: Date, timeZone: TimeZone = .current) -> String {
        let formatter = DateFormatter()
        formatter.locale = french
        formatter.timeZone = timeZone
        formatter.dateFormat = "d MMM yyyy"
        return formatter.string(from: date)
    }

    /// `Paris · 10 janv. 2026`, or just the date without a location.
    static func subtitle(_ activity: ActivitySummary, timeZone: TimeZone = .current) -> String {
        [activity.location?.nilIfBlank, date(activity.startTime, timeZone: timeZone)]
            .compactMap { $0 }
            .joined(separator: " · ")
    }

    private static let french = Locale(identifier: "fr_FR")
}

private extension String {
    var nilIfBlank: String? {
        trimmingCharacters(in: .whitespaces).isEmpty ? nil : self
    }
}
