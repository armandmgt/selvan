package fr.armandmgt.selvan.features.dashboard

import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Test

class NotificationBadgeTest {
    private val job = Job()
    private val api = FakeDashboardApi()
    private val badge = NotificationBadge(api, CoroutineScope(Dispatchers.Unconfined + job))

    @After
    fun tearDown() = job.cancel()

    @Test
    fun `starts empty and does not fetch on its own`() {
        assertEquals(0, badge.count.value)
        assertEquals(0, api.notificationCalls)
    }

    @Test
    fun `app foreground refetches the counts`() {
        badge.onAppForeground()

        assertEquals(1, api.notificationCalls)
        assertEquals(2, badge.count.value)
    }

    @Test
    fun `refresh adds awaiting names and overdue components`() {
        api.notifications = ApiResult.Ok(NotificationCounts(awaitingName = 3, componentsOverdue = 4))

        badge.refresh()

        assertEquals(7, badge.count.value)
    }

    @Test
    fun `a failed refetch keeps the last count`() {
        badge.refresh()
        api.notifications = ApiResult.Failed(ApiFailure.network())

        badge.refresh()

        assertEquals(2, badge.count.value)
    }

    @Test
    fun `a Hotwire page sets it over the bridge`() {
        badge.set(5)
        assertEquals(5, badge.count.value)

        badge.set(-1)
        assertEquals(0, badge.count.value)
        assertEquals(0, api.notificationCalls)
    }
}
