package fr.armandmgt.selvan.main

/** What the floating action button does on the current tab. */
enum class FabMode {
    /** Opens the native recording screen. */
    Record,

    /** A recording is open: the same screen, in red, on every tab. */
    RecordInProgress,

    /** The web "new activity" form. */
    NewActivity,

    /** The web "new planned route" form. */
    NewRoute,
}

/**
 * Everything the app-owned tab bar, the FAB and its badge render from. Plain
 * data with no Android types, so the rules live in JVM tests instead of in the
 * Activity's view plumbing.
 *
 * [selectedTab] is a tab's navigator name (see [mainTabs]), the same identifier
 * the server's path configuration uses to tag a section with its owning tab.
 */
data class TabBarState(
    val selectedTab: String = DASHBOARD_TAB,
    /** A recording is open, including one a kill left for the recording screen to restore. */
    val recordingInProgress: Boolean = false,
    /** Recordings that never reached the server. */
    val unsentCount: Int = 0,
    /** The selected tab is presenting a modal destination (e.g. a "/new" form). */
    val modalShowing: Boolean = false,
    val keyboardVisible: Boolean = false,
    /** The selected tab shows its root screen, not a pushed one. */
    val atTabRoot: Boolean = true,
    /** Sorties à nommer plus entretiens en retard: the count on the Tableau de bord tab. */
    val dashboardBadge: Int = 0,
) {
    /** A recording in progress wins on every tab, so it stays one tap away. */
    val fabMode: FabMode
        get() = when {
            recordingInProgress -> FabMode.RecordInProgress
            selectedTab == ACTIVITIES_TAB -> FabMode.NewActivity
            selectedTab == PLANNED_ROUTES_TAB -> FabMode.NewRoute
            else -> FabMode.Record
        }

    /** Hidden under modals and while the keyboard is up. */
    val barVisible: Boolean
        get() = !modalShowing && !keyboardVisible

    /** The "⋯" menu belongs to tab roots only: pushed screens and modals show their own actions. */
    val menuVisible: Boolean
        get() = atTabRoot && !modalShowing

    /** The FAB floats over the web content, so a modal would overlap it. */
    val fabVisible: Boolean
        get() = !modalShowing

    /** Only the Record FAB carries the unsent count: the "+" modes have nothing to do with recordings. */
    val badgeCount: Int
        get() = if (fabVisible && fabMode == FabMode.Record) unsentCount else 0

    companion object {
        const val DASHBOARD_TAB = "dashboard"
        const val ACTIVITIES_TAB = "activities"
        const val PLANNED_ROUTES_TAB = "planned_routes"
    }
}
