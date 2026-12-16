package fr.armandmgt.selvan.features.activity

import fr.armandmgt.selvan.features.dashboard.ApiFailure
import fr.armandmgt.selvan.features.dashboard.ApiResult
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.runBlocking
import okhttp3.OkHttpClient
import okhttp3.mockwebserver.MockResponse
import okhttp3.mockwebserver.MockWebServer
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test

class ActivityDetailControllerTest {
    private class FakeActions : ActivityActionsApi {
        val calls = mutableListOf<String>()
        var failure: ApiFailure? = null
        var shareUrl: String? = "https://selvan.test/a/abc"

        private fun <T> result(value: T): ApiResult<T> = failure?.let { ApiResult.Failed(it) } ?: ApiResult.Ok(value)

        override suspend fun setVisibility(id: Long, visibility: Visibility): ApiResult<VisibilityUpdate> {
            calls += "visibility $id ${visibility.wire}"
            return result(VisibilityUpdate(visibility.wire, if (visibility == Visibility.Private) null else shareUrl))
        }

        override suspend fun delete(id: Long): ApiResult<Unit> {
            calls += "delete $id"
            return result(Unit)
        }

        override suspend fun removeBestEffort(id: Long): ApiResult<Unit> {
            calls += "remove $id"
            return result(Unit)
        }

        override suspend fun restoreBestEffort(id: Long): ApiResult<Unit> {
            calls += "restore $id"
            return result(Unit)
        }
    }

    private val actions = FakeActions()
    private val pushed = mutableListOf<String>()
    private val shared = mutableListOf<String>()
    private var finished = 0
    private var loads = 0
    private var document = Golden.show()

    private fun controller() = ActivityDetailController(
        id = 9001,
        scope = CoroutineScope(Dispatchers.Unconfined),
        load = {
            loads++
            ActivityLoad.Loaded(document, Golden.streams())
        },
        api = actions,
        router = { pushed += it },
        share = { shared += it },
        finish = { finished++ },
    ).also { it.reload() }

    private fun ActivityDetailController.model() = (state as ActivityDetailState.Loaded).model

    private fun effort(c: ActivityDetailController, key: String) =
        (c.model().efforts.best + c.model().efforts.segments).first { it.key == key }

    @Test
    fun `visibility patches once and updates the link`() {
        document = document.copy(visibility = "private", shareUrl = null)
        val c = controller()
        assertFalse(c.model().canShare)
        c.onVisibility(Visibility.Shareable)
        assertEquals(listOf("visibility 9001 shareable"), actions.calls)
        assertEquals(Visibility.Shareable, c.model().visibility)
        assertEquals("https://selvan.test/a/abc", c.model().shareUrl)
        assertTrue(c.model().canShare)
        c.onVisibility(Visibility.Private)
        assertFalse(c.model().canShare)
        assertNull(c.model().shareUrl)
        // Picking the current visibility is not a call.
        c.onVisibility(Visibility.Private)
        assertEquals(2, actions.calls.size)
    }

    @Test
    fun `a failed visibility call keeps the state and shows the message`() {
        val c = controller()
        actions.failure = ApiFailure(422, "validation_failed", "Certaines informations ne sont pas valides.")
        c.onVisibility(Visibility.Public)
        assertEquals(Visibility.Shareable, c.model().visibility)
        assertEquals("Certaines informations ne sont pas valides.", c.message)
        c.onDismissMessage()
        assertNull(c.message)
    }

    @Test
    fun `share hands the signed url to the sheet only when shareable`() {
        val c = controller()
        c.onShare()
        assertEquals(listOf(Golden.show().shareUrl), shared)
        document = document.copy(visibility = "private", shareUrl = null)
        val priv = controller()
        priv.onShare()
        assertEquals(1, shared.size)
    }

    @Test
    fun `delete confirms, calls DELETE, then pops`() {
        val c = controller()
        c.onDeleteRequested()
        assertEquals(Confirmation.DeleteActivity, c.confirmation)
        assertTrue(actions.calls.isEmpty())
        c.onConfirm()
        assertEquals(listOf("delete 9001"), actions.calls)
        assertEquals(1, finished)
        assertNull(c.confirmation)
    }

    @Test
    fun `cancelling a confirm calls nothing`() {
        val c = controller()
        c.onDeleteRequested()
        c.onDismissConfirm()
        c.onConfirm()
        assertTrue(actions.calls.isEmpty())
        assertEquals(0, finished)
    }

    @Test
    fun `a failed delete stays on the screen with the message`() {
        val c = controller()
        actions.failure = ApiFailure(404, "not_found", "Cet élément est introuvable.")
        c.onDeleteRequested()
        c.onConfirm()
        assertEquals(0, finished)
        assertEquals("Cet élément est introuvable.", c.message)
        assertTrue(c.state is ActivityDetailState.Loaded)
    }

    @Test
    fun `Retirer confirms then removes and refetches`() {
        val c = controller()
        c.onEffortActionRequested(effort(c, "Best-9201"))
        assertTrue(c.confirmation is Confirmation.RemoveEffort)
        c.onConfirm()
        assertEquals(listOf("remove 9201"), actions.calls)
        assertEquals(2, loads)
    }

    @Test
    fun `Rétablir confirms then restores`() {
        val c = controller()
        val row = effort(c, "Best-9203")
        assertTrue(row.removed)
        c.onEffortActionRequested(row)
        assertTrue(c.confirmation is Confirmation.RestoreEffort)
        c.onConfirm()
        assertEquals(listOf("restore 9203"), actions.calls)
    }

    @Test
    fun `a failed effort call shows the message and does not refetch`() {
        val c = controller()
        actions.failure = ApiFailure(404, "not_found", "Cet élément est introuvable.")
        c.onEffortActionRequested(effort(c, "Best-9201"))
        c.onConfirm()
        assertEquals("Cet élément est introuvable.", c.message)
        assertEquals(1, loads)
    }

    @Test
    fun `segment efforts have no remove action`() {
        val c = controller()
        c.onEffortActionRequested(effort(c, "Segment-9301"))
        assertNull(c.confirmation)
    }

    @Test
    fun `Modifier opens the edit form and the next resume refetches`() {
        val c = controller()
        c.onResumed()
        assertEquals(1, loads)
        c.onModify()
        assertEquals(listOf("/activities/9001/edit"), pushed)
        assertEquals(1, loads)
        c.onResumed()
        assertEquals(2, loads)
        c.onResumed()
        assertEquals(2, loads)
    }
}

class ActivityActionsApiTest {
    private lateinit var server: MockWebServer
    private lateinit var api: HttpActivityActionsApi

    @Before
    fun setUp() {
        server = MockWebServer().also { it.start() }
        api = HttpActivityActionsApi(OkHttpClient(), server.url("/").toString())
    }

    @After
    fun tearDown() = server.shutdown()

    @Test
    fun `visibility is one PATCH with the form field`() = runBlocking {
        server.enqueue(MockResponse().setBody(Golden.read("activity_update_visibility")))
        val result = api.setVisibility(9001, Visibility.Shareable) as ApiResult.Ok
        assertEquals("shareable", result.value.visibility)
        assertTrue(result.value.shareUrl!!.contains("/a/"))
        val request = server.takeRequest()
        assertEquals("PATCH", request.method)
        assertEquals("/activities/9001.json", request.path)
        assertEquals("application/json", request.getHeader("Accept"))
        assertEquals("activity%5Bvisibility%5D=shareable", request.body.readUtf8())
    }

    @Test
    fun `delete is DELETE and accepts 204`() = runBlocking {
        server.enqueue(MockResponse().setResponseCode(204))
        assertTrue(api.delete(9001) is ApiResult.Ok)
        val request = server.takeRequest()
        assertEquals("DELETE", request.method)
        assertEquals("/activities/9001.json", request.path)
    }

    @Test
    fun `remove and restore patch the best effort`() = runBlocking {
        server.enqueue(MockResponse().setBody(Golden.read("best_effort_update_removed")))
        server.enqueue(MockResponse().setBody(Golden.read("best_effort_update_restored")))
        assertTrue(api.removeBestEffort(1) is ApiResult.Ok)
        assertTrue(api.restoreBestEffort(1) is ApiResult.Ok)
        val remove = server.takeRequest()
        val restore = server.takeRequest()
        assertEquals("PATCH /best_efforts/1.json", "${remove.method} ${remove.path}")
        assertEquals("best_effort%5Bremoved%5D=true", remove.body.readUtf8())
        assertEquals("PATCH /best_efforts/1.json", "${restore.method} ${restore.path}")
        assertEquals("best_effort%5Bremoved%5D=false", restore.body.readUtf8())
    }

    @Test
    fun `an error envelope surfaces its French message`() = runBlocking {
        server.enqueue(MockResponse().setResponseCode(404).setBody(Golden.read("error_not_found")))
        val failed = api.delete(1) as ApiResult.Failed
        assertEquals("not_found", failed.failure.code)
        assertEquals("Cet élément est introuvable.", failed.failure.message)
    }

    @Test
    fun `a dead connection is a network failure`() = runBlocking {
        server.shutdown()
        assertEquals("network", (api.delete(1) as ApiResult.Failed).failure.code)
    }
}

class ActivityEffortsModelTest {
    private val efforts = ActivityDetailModel.from(Golden.show(), Golden.streams()).efforts

    @Test
    fun `best efforts keep the server order with labels, badges and ranges`() {
        assertEquals(listOf("10 km", "20 km", "Puissance 5 min"), efforts.best.map { it.title })
        val first = efforts.best[0]
        assertEquals("25:00", first.value)
        assertEquals("PR", first.badge)
        assertEquals(5..60, first.range)
        assertEquals("24 km/h", first.rate)
    }

    @Test
    fun `a removed effort has no badge and is marked`() {
        val removed = efforts.best[1]
        assertTrue(removed.removed)
        assertNull(removed.badge)
    }

    @Test
    fun `power efforts show watts, no rate, and no range without GPS`() {
        val power = efforts.best[2]
        assertEquals("210 W", power.value)
        assertNull(power.rate)
        assertNull(power.range)
        assertEquals("2e", power.badge)
    }

    @Test
    fun `running efforts show a pace`() {
        val run = Golden.show().copy(sportCategory = "running")
        assertEquals("2:30 /km", ActivityDetailModel.from(run, Golden.streams()).efforts.best[0].rate)
    }

    @Test
    fun `segment efforts carry the segment for the leaderboard`() {
        val segment = efforts.segments.single()
        assertEquals("Montée test", segment.title)
        assertEquals(9101L, segment.segmentId)
        assertEquals("1:30", segment.value)
        assertEquals(10..50, segment.range)
    }

    @Test
    fun `visibility and share link come from the document`() {
        val model = ActivityDetailModel.from(Golden.show(), Golden.streams())
        assertEquals(Visibility.Shareable, model.visibility)
        assertTrue(model.canShare)
    }
}
