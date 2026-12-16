package fr.armandmgt.selvan.features.dashboard

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class DashboardDecoderTest {
    @Test
    fun `decodes the dashboard golden`() {
        val dashboard = Golden.dashboard()

        assertEquals(listOf("week", "month", "year", "all"), dashboard.periods.map { it.key })
        val week = dashboard.period(PeriodKey.Week)!!
        assertEquals(45000.0, week.distance, 0.0)
        assertEquals(7200, week.movingTime)
        assertEquals(400.0, week.elevationGain, 0.0)
        assertEquals(350, week.deltaPct)
        assertEquals(12, week.buckets.size)
        assertEquals("2025-10-27", week.buckets.first().start)
        assertNull(dashboard.period(PeriodKey.Month)!!.deltaPct)

        assertEquals(listOf(9000013L), dashboard.awaitingName.map { it.id })
        val component = dashboard.overdueComponents.single()
        assertEquals("chain", component.kind)
        assertNull(component.nickname)
        assertEquals("/gears/9000002", component.gearPath())

        assertNotNull(dashboard.records.cycling)
        assertEquals(9000011L, dashboard.records.running!!.longestDistance!!.activityId)
        assertEquals(4, dashboard.recent.size)
        assertEquals(9000010L, dashboard.recent.first().id)
        assertNull(dashboard.recent[1].totalElevationGain)
    }

    @Test
    fun `decodes the empty user golden`() {
        val dashboard = Golden.dashboard("dashboard_show_empty")

        assertTrue(dashboard.isEmpty)
        assertEquals(4, dashboard.periods.size)
        assertTrue(dashboard.periods.all { it.count == 0 && it.distance == 0.0 })
        assertTrue(dashboard.awaitingName.isEmpty())
        assertTrue(dashboard.overdueComponents.isEmpty())
        assertNull(dashboard.records.cycling)
        assertNull(dashboard.records.running)
    }

    @Test
    fun `decodes the notifications golden`() {
        val counts = ApiJson.decodeFromString<NotificationCounts>(Golden.read("notifications_show"))

        assertEquals(1, counts.awaitingName)
        assertEquals(1, counts.componentsOverdue)
        assertEquals(2, counts.total)
    }
}
