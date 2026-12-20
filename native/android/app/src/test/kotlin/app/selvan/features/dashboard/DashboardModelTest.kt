package app.selvan.features.dashboard

import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test

/** Answers instantly, so with an Unconfined scope every trigger completes before the call returns. */
class FakeDashboardApi : DashboardApi {
    var dashboard: ApiResult<Dashboard> = ApiResult.Ok(Golden.dashboard())
    var notifications: ApiResult<NotificationCounts> = ApiResult.Ok(NotificationCounts(1, 1))
    var naming: ApiResult<String> = ApiResult.Ok("Ma sortie")

    var dashboardCalls = 0
    var notificationCalls = 0
    val named = mutableListOf<Pair<Long, String>>()

    override suspend fun dashboard(): ApiResult<Dashboard> { dashboardCalls++; return dashboard }
    override suspend fun notifications(): ApiResult<NotificationCounts> { notificationCalls++; return notifications }
    override suspend fun nameActivity(id: Long, name: String): ApiResult<String> { named += id to name; return naming }
}

class DashboardModelTest {
    private val job = Job()
    private val scope = CoroutineScope(Dispatchers.Unconfined + job)
    private lateinit var api: FakeDashboardApi
    private lateinit var badge: NotificationBadge
    private lateinit var model: DashboardModel

    @Before
    fun setUp() {
        api = FakeDashboardApi()
        badge = NotificationBadge(api, scope)
        model = DashboardModel(api, badge, scope)
    }

    @After
    fun tearDown() = job.cancel()

    @Test
    fun `nothing is fetched until the screen is visible`() {
        assertEquals(0, api.dashboardCalls)
        assertNull(model.state.value.dashboard)
    }

    @Test
    fun `becoming visible fetches, staying visible does not`() {
        model.setVisible(true)
        model.setVisible(true)

        assertEquals(1, api.dashboardCalls)
        assertEquals(4, model.state.value.dashboard!!.periods.size)
    }

    @Test
    fun `reappearing refetches (back, modal dismiss, tab switch, app foreground)`() {
        model.setVisible(true)
        model.setVisible(false)
        assertEquals(1, api.dashboardCalls)

        model.setVisible(true)
        assertEquals(2, api.dashboardCalls)
    }

    @Test
    fun `pull to refresh fetches`() {
        model.setVisible(true)
        model.onPullToRefresh()

        assertEquals(2, api.dashboardCalls)
    }

    @Test
    fun `re-tapping the active tab scrolls to top and refetches`() {
        model.setVisible(true)
        val before = model.state.value.scrollToTop

        model.onTabReselected()

        assertEquals(before + 1, model.state.value.scrollToTop)
        assertEquals(2, api.dashboardCalls)
    }

    @Test
    fun `every fetch also refetches the badge`() {
        model.setVisible(true)
        assertEquals(1, api.notificationCalls)
        assertEquals(2, badge.count.value)

        model.onPullToRefresh()
        assertEquals(2, api.notificationCalls)
    }

    @Test
    fun `a failed first load shows the error and a later success clears it`() {
        api.dashboard = ApiResult.Failed(ApiFailure.network())
        model.setVisible(true)
        assertNull(model.state.value.dashboard)
        assertNotNull(model.state.value.error)
        assertFalse(model.state.value.loading)

        api.dashboard = ApiResult.Ok(Golden.dashboard())
        model.onPullToRefresh()
        assertNull(model.state.value.error)
        assertNotNull(model.state.value.dashboard)
    }

    @Test
    fun `a failed refresh keeps the dashboard on screen`() {
        model.setVisible(true)
        api.dashboard = ApiResult.Failed(ApiFailure.network())

        model.onPullToRefresh()

        assertNotNull(model.state.value.dashboard)
        assertNotNull(model.state.value.error)
    }

    @Test
    fun `opens on Semaine and selecting a period is not refetched`() {
        assertEquals(PeriodKey.Week, model.state.value.period)
        model.setVisible(true)

        model.selectPeriod(PeriodKey.All)

        assertEquals(PeriodKey.All, model.state.value.period)
        assertEquals(1, api.dashboardCalls)
    }

    @Test
    fun `naming success drops the row locally and refetches the badge`() {
        model.setVisible(true)
        val notificationsBefore = api.notificationCalls
        api.notifications = ApiResult.Ok(NotificationCounts(0, 1))

        model.onDraftChanged(9000013, "  Ma sortie ")
        model.saveName(9000013)

        assertEquals(listOf(9000013L to "Ma sortie"), api.named)
        val state = model.state.value
        assertTrue(state.dashboard!!.awaitingName.isEmpty())
        assertTrue(state.naming.isEmpty())
        assertEquals(notificationsBefore + 1, api.notificationCalls)
        assertEquals(1, badge.count.value)
        // Only the row left: no full dashboard refetch.
        assertEquals(1, api.dashboardCalls)
    }

    @Test
    fun `naming renames the activity's recent row to the name as saved`() {
        api.dashboard = ApiResult.Ok(Golden.dashboard().let { d -> d.copy(recent = d.recent.map { it.copy(name = "Sortie") }) })
        model.setVisible(true)
        val named = model.state.value.dashboard!!.recent.first().id
        api.naming = ApiResult.Ok("Ma sortie")

        model.onDraftChanged(named, "Ma sortie")
        model.saveName(named)

        val recent = model.state.value.dashboard!!.recent
        assertEquals("Ma sortie", recent.first().name)
        assertTrue(recent.drop(1).all { it.name == "Sortie" })
    }

    @Test
    fun `naming 422 shows fields name under the row and keeps it`() {
        model.setVisible(true)
        api.naming = ApiResult.Failed(
            ApiFailure(422, "validation_failed", "Certaines informations ne sont pas valides.", mapOf("name" to listOf("blank"))),
        )

        model.onDraftChanged(9000013, "")
        model.saveName(9000013)

        val state = model.state.value
        assertEquals(1, state.dashboard!!.awaitingName.size)
        val naming = state.namingFor(9000013)
        assertEquals("Le nom ne peut pas être vide.", naming.error)
        assertFalse(naming.saving)
    }

    @Test
    fun `editing the draft clears the row's error`() {
        model.setVisible(true)
        api.naming = ApiResult.Failed(ApiFailure(422, "validation_failed", "x", mapOf("name" to listOf("too_long"))))
        model.saveName(9000013)
        assertEquals("Ce nom est trop long.", model.state.value.namingFor(9000013).error)

        model.onDraftChanged(9000013, "court")

        assertNull(model.state.value.namingFor(9000013).error)
        assertEquals("court", model.state.value.namingFor(9000013).draft)
    }

    @Test
    fun `a network failure while naming keeps the row and says so`() {
        model.setVisible(true)
        api.naming = ApiResult.Failed(ApiFailure.network())

        model.saveName(9000013)

        assertEquals(1, model.state.value.dashboard!!.awaitingName.size)
        assertEquals("Impossible de joindre le serveur.", model.state.value.namingFor(9000013).error)
    }
}
