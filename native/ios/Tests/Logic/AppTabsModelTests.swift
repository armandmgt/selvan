import Testing

@Suite("AppTabsModel")
struct AppTabsModelTests {
    @Test("the dashboard is selected first")
    func startsOnDashboard() {
        #expect(AppTabsModel().selection == .dashboard)
    }

    @Test("each tab starts on the path the path configuration matches", arguments: [
        (AppTab.dashboard, "/"),
        (.activities, "/activities"),
        (.plannedRoutes, "/planned_routes"),
    ])
    func startPaths(tab: AppTab, path: String) {
        #expect(tab.url.path == path)
    }

    @Test("tapping another tab switches to it")
    func switchesTab() {
        let model = AppTabsModel()
        #expect(model.select(.activities) == .switched)
        #expect(model.selection == .activities)
    }

    @Test("tapping the shown tab again is a reselect and keeps the selection")
    func reselectsTab() {
        let model = AppTabsModel()
        model.select(.plannedRoutes)
        #expect(model.select(.plannedRoutes) == .reselected)
        #expect(model.selection == .plannedRoutes)
    }

    @Test("each tab picks its FAB", arguments: [
        (AppTab.dashboard, FabMode.record),
        (.activities, .newActivity),
        (.plannedRoutes, .newRoute),
    ])
    func fabFollowsTab(tab: AppTab, mode: FabMode) {
        let model = AppTabsModel()
        model.select(tab)
        #expect(model.fabMode == mode)
    }

    @Test("a live recording keeps the record FAB on every tab", arguments: AppTab.allCases)
    func recordingWins(tab: AppTab) {
        let model = AppTabsModel()
        model.select(tab)
        model.isRecording = true
        #expect(model.fabMode == .recording)
        #expect(model.fabMode.accessibilityLabel == "Enregistrement en cours")
    }

    @Test("the unsent badge shows only on the idle record FAB")
    func unsentBadge() {
        let model = AppTabsModel()
        #expect(model.unsentBadge == nil)

        model.unsentCount = 2
        #expect(model.unsentBadge == 2)

        model.select(.activities)
        #expect(model.unsentBadge == nil)

        model.select(.dashboard)
        model.isRecording = true
        #expect(model.unsentBadge == nil)
    }

    @Test("the web's notification count badges the Tableau de bord tab only")
    func notificationBadge() {
        let model = AppTabsModel()
        #expect(model.badge(for: .dashboard) == 0)

        model.notificationCount = 3
        #expect(model.badge(for: .dashboard) == 3)
        #expect(model.badge(for: .activities) == 0)
        #expect(model.badge(for: .plannedRoutes) == 0)

        model.notificationCount = 0
        #expect(model.badge(for: .dashboard) == 0)
    }

    @Test("path-configuration tab names map to tabs")
    func tabNames() {
        #expect(AppTab(rawValue: "dashboard") == .dashboard)
        #expect(AppTab(rawValue: "activities") == .activities)
        #expect(AppTab(rawValue: "planned_routes") == .plannedRoutes)
        #expect(AppTab(rawValue: "settings") == nil)
    }
}
