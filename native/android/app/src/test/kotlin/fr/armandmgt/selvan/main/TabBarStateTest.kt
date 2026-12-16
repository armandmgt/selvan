package fr.armandmgt.selvan.main

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class TabBarStateTest {
    private val dashboard = TabBarState()
    private val activities = TabBarState(selectedTab = TabBarState.ACTIVITIES_TAB)
    private val routes = TabBarState(selectedTab = TabBarState.PLANNED_ROUTES_TAB)

    @Test
    fun `the menu shows on tab roots only, never under a modal`() {
        assertTrue(dashboard.menuVisible)
        assertTrue(routes.menuVisible)
        assertFalse(activities.copy(atTabRoot = false).menuVisible)
        assertFalse(dashboard.copy(modalShowing = true).menuVisible)
    }

    @Test
    fun `the FAB follows the selected tab`() {
        assertEquals(FabMode.Record, dashboard.fabMode)
        assertEquals(FabMode.NewActivity, activities.fabMode)
        assertEquals(FabMode.NewRoute, routes.fabMode)
    }

    @Test
    fun `a recording in progress wins on every tab`() {
        listOf(dashboard, activities, routes).forEach {
            assertEquals(FabMode.RecordInProgress, it.copy(recordingInProgress = true).fabMode)
        }
    }

    @Test
    fun `the bar hides under a modal and with the keyboard`() {
        assertTrue(dashboard.barVisible)
        assertFalse(dashboard.copy(modalShowing = true).barVisible)
        assertFalse(dashboard.copy(keyboardVisible = true).barVisible)
        assertFalse(dashboard.copy(modalShowing = true, keyboardVisible = true).barVisible)
    }

    @Test
    fun `the FAB hides under a modal but not with the keyboard`() {
        assertTrue(dashboard.copy(keyboardVisible = true).fabVisible)
        assertFalse(dashboard.copy(modalShowing = true).fabVisible)
    }

    @Test
    fun `the unsent badge counts on the Record FAB only`() {
        assertEquals(3, dashboard.copy(unsentCount = 3).badgeCount)
        assertEquals(0, activities.copy(unsentCount = 3).badgeCount)
        assertEquals(0, routes.copy(unsentCount = 3).badgeCount)
        assertEquals(0, dashboard.copy(unsentCount = 3, recordingInProgress = true).badgeCount)
        assertEquals(0, dashboard.copy(unsentCount = 3, modalShowing = true).badgeCount)
        assertEquals(0, dashboard.badgeCount)
    }

    @Test
    fun `tab names match the navigator configurations`() {
        assertEquals(
            listOf(TabBarState.DASHBOARD_TAB, TabBarState.ACTIVITIES_TAB, TabBarState.PLANNED_ROUTES_TAB),
            mainTabs.map { it.configuration.name },
        )
    }
}
