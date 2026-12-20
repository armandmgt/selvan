import Foundation
import Observation

/// The authenticated tabs. `rawValue` is the `tab` identifier the server's path
/// configuration tags each section with (`ConfigurationsController::TAB_RULES`),
/// which cross-tab routing matches on.
enum AppTab: String, CaseIterable, Identifiable {
    case dashboard
    case activities
    case plannedRoutes = "planned_routes"

    var id: Self { self }

    var title: String {
        switch self {
        case .dashboard: "Tableau de bord"
        case .activities: "Activités"
        case .plannedRoutes: "Parcours"
        }
    }

    var systemImage: String {
        switch self {
        case .dashboard: "chart.bar"
        case .activities: "bicycle"
        case .plannedRoutes: "point.topleft.down.to.point.bottomright.curvepath"
        }
    }

    var url: URL {
        switch self {
        // The path configuration matches on the path, which is empty without the slash.
        case .dashboard: AppConfig.baseURL.appending(path: "/")
        case .activities: AppConfig.baseURL.appendingPathComponent("activities")
        case .plannedRoutes: AppConfig.baseURL.appendingPathComponent("planned_routes")
        }
    }
}

/// What the floating action button does. A live recording wins on every tab, so
/// it stays reachable from anywhere; otherwise the dashboard records and the
/// other tabs open their web "new" form.
enum FabMode: Equatable {
    case record
    case recording
    case newActivity
    case newRoute

    var systemImage: String {
        switch self {
        case .record, .recording: "record.circle"
        case .newActivity, .newRoute: "plus"
        }
    }

    var accessibilityLabel: String {
        switch self {
        case .record: "Enregistrer"
        case .recording: "Enregistrement en cours"
        case .newActivity: "Nouvelle activité"
        case .newRoute: "Nouveau parcours"
        }
    }
}

extension Notification.Name {
    /// Posted on every tab-bar tap, with an `AppTabSelection` as the object. A
    /// tab switch doesn't reliably reach the tab's screens as appearance callbacks.
    static let appTabSelected = Notification.Name("AppTabSelected")
}

struct AppTabSelection {
    let tab: AppTab
    let change: AppTabsModel.SelectionChange
}

/// Tab selection, FAB mode and the badges as plain state. The hosting
/// controller feeds it the recording state and acts on what `select` returns.
@Observable
final class AppTabsModel {
    enum SelectionChange: Equatable {
        case switched
        /// The shown tab was tapped again: its stack pops to the root.
        case reselected
    }

    private(set) var selection: AppTab = .dashboard
    var isRecording = false
    var unsentCount = 0
    /// Sorties à nommer plus components overdue for service: set by
    /// `NotificationBadge`, and by Hotwire pages over the `notification-count` bridge.
    var notificationCount = 0

    @discardableResult
    func select(_ tab: AppTab) -> SelectionChange {
        guard tab != selection else { return .reselected }
        selection = tab
        return .switched
    }

    var fabMode: FabMode {
        if isRecording { return .recording }
        switch selection {
        case .dashboard: return .record
        case .activities: return .newActivity
        case .plannedRoutes: return .newRoute
        }
    }

    /// The tab bar badge; 0 hides it.
    func badge(for tab: AppTab) -> Int {
        tab == .dashboard ? notificationCount : 0
    }

    /// The unsent-recordings count shown on the Record button, `nil` when hidden.
    var unsentBadge: Int? {
        fabMode == .record && unsentCount > 0 ? unsentCount : nil
    }
}
