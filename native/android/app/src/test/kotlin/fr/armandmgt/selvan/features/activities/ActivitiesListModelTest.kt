package fr.armandmgt.selvan.features.activities

import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.launch
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.IOException

/** Scripted API: each call pops the next response, and gated ones stay in flight until completed. */
private class FakeApi : ActivitiesApi {
    val cursors = mutableListOf<String?>()
    private val pending = ArrayDeque<CompletableDeferred<ActivitiesPage>>()

    fun enqueue(page: ActivitiesPage) = CompletableDeferred(page).also { pending.addLast(it) }

    fun enqueueGate() = CompletableDeferred<ActivitiesPage>().also { pending.addLast(it) }

    fun enqueueFailure() = CompletableDeferred<ActivitiesPage>().also {
        it.completeExceptionally(IOException("offline"))
        pending.addLast(it)
    }

    override suspend fun page(cursor: String?): ActivitiesPage {
        cursors += cursor
        return pending.removeFirst().await()
    }
}

class ActivitiesListModelTest {
    private val job = Job()
    private val api = FakeApi()
    private val routed = mutableListOf<String>()
    private val model = ActivitiesListModel(
        api = api,
        router = { routed += it },
        scope = CoroutineScope(Dispatchers.Unconfined + job),
        baseUrl = "https://selvan.test",
    )

    @After fun cancel() = job.cancel()

    private fun activity(id: Long) = ActivitySummary(id, "Sortie $id", "bike", "2026-01-10T09:00:00+01:00")

    private fun page(vararg ids: Long, next: String? = null) = ActivitiesPage(ids.map(::activity), next)

    private val ids get() = model.state.value.items.map { it.id }

    @Test
    fun `first appearance loads the first page`() {
        val gate = api.enqueueGate()
        model.onAppeared()
        assertEquals(ListPhase.Loading, model.state.value.phase)

        gate.complete(page(1, 2, next = "c1"))

        assertEquals(listOf<String?>(null), api.cursors)
        assertEquals(ListPhase.Content, model.state.value.phase)
        assertEquals(listOf(1L, 2L), ids)
    }

    @Test
    fun `an empty first page shows the empty state`() {
        api.enqueue(page())
        model.onAppeared()
        assertEquals(ListPhase.Empty, model.state.value.phase)
    }

    @Test
    fun `a failed first load shows the error state and retry loads`() {
        api.enqueueFailure()
        model.onAppeared()
        assertEquals(ListPhase.Error, model.state.value.phase)

        api.enqueue(page(1))
        model.onRetry()

        assertEquals(ListPhase.Content, model.state.value.phase)
        assertEquals(2, api.cursors.size)
    }

    @Test
    fun `scrolling appends the following page with its cursor`() {
        api.enqueue(page(1, 2, next = "c1"))
        model.onAppeared()
        api.enqueue(page(3, next = null))

        model.loadMore()

        assertEquals(listOf(null, "c1"), api.cursors)
        assertEquals(listOf(1L, 2L, 3L), ids)
        assertEquals(null, model.state.value.nextPage)
    }

    @Test
    fun `no more fetching once the last page is in`() {
        api.enqueue(page(1))
        model.onAppeared()

        model.loadMore()

        assertEquals(1, api.cursors.size)
    }

    @Test
    fun `a page already loading is not requested twice`() {
        api.enqueue(page(1, next = "c1"))
        model.onAppeared()
        val gate = api.enqueueGate()

        model.loadMore()
        model.loadMore()
        gate.complete(page(2))

        assertEquals(listOf(null, "c1"), api.cursors)
    }

    @Test
    fun `a failed page keeps the rows and the cursor so scrolling retries`() {
        api.enqueue(page(1, next = "c1"))
        model.onAppeared()
        api.enqueueFailure()
        model.loadMore()

        assertEquals(listOf(1L), ids)
        assertEquals("c1", model.state.value.nextPage)
        assertFalse(model.state.value.loadingMore)
    }

    @Test
    fun `reappearing refetches the first page and resets paging`() {
        api.enqueue(page(1, next = "c1"))
        model.onAppeared()
        api.enqueue(page(2, next = "c2"))
        model.loadMore()

        api.enqueue(page(9, 1, next = "c9"))
        model.onAppeared()

        assertEquals(listOf(null, "c1", null), api.cursors)
        assertEquals(listOf(9L, 1L), ids)
        assertEquals("c9", model.state.value.nextPage)
    }

    @Test
    fun `a refetch keeps the rows showing without a spinner`() {
        api.enqueue(page(1))
        model.onAppeared()
        val gate = api.enqueueGate()

        model.onAppeared()

        assertEquals(ListPhase.Content, model.state.value.phase)
        assertFalse(model.state.value.pulling)
        gate.complete(page(1, 2))
        assertEquals(listOf(1L, 2L), ids)
    }

    @Test
    fun `a failed refetch leaves the rows alone`() {
        api.enqueue(page(1))
        model.onAppeared()
        api.enqueueFailure()

        model.onAppeared()

        assertEquals(ListPhase.Content, model.state.value.phase)
        assertEquals(listOf(1L), ids)
    }

    @Test
    fun `refetches do not stack while one is in flight`() {
        val gate = api.enqueueGate()
        model.onAppeared()

        model.onAppeared()
        model.onPullToRefresh()
        model.onTabReselected()

        assertEquals(1, api.cursors.size)
        assertTrue(model.state.value.pulling)
        gate.complete(page(1))
        assertFalse(model.state.value.pulling)
    }

    @Test
    fun `pull to refresh shows the indicator until the fetch lands`() {
        api.enqueue(page(1))
        model.onAppeared()
        val gate = api.enqueueGate()

        model.onPullToRefresh()
        assertTrue(model.state.value.pulling)
        gate.complete(page(1, 2))

        assertFalse(model.state.value.pulling)
        assertEquals(listOf(1L, 2L), ids)
    }

    @Test
    fun `re-tapping the tab scrolls to top and refetches`() {
        api.enqueue(page(1))
        model.onAppeared()
        var scrolls = 0
        CoroutineScope(Dispatchers.Unconfined + job).launch { model.scrollToTop.collect { scrolls++ } }
        api.enqueue(page(1, 2))

        model.onTabReselected()

        assertEquals(1, scrolls)
        assertEquals(2, api.cursors.size)
        assertEquals(listOf(1L, 2L), ids)
    }

    @Test
    fun `a refetch cancels the paging fetch and drops its result`() {
        api.enqueue(page(1, next = "c1"))
        model.onAppeared()
        val more = api.enqueueGate()
        model.loadMore()
        api.enqueue(page(7))

        model.onAppeared()
        more.complete(page(2))

        assertEquals(listOf(7L), ids)
        assertFalse(model.state.value.loadingMore)
    }

    @Test
    fun `tapping a row routes the activity url through the router`() {
        model.onRowTapped(activity(42))

        assertEquals(listOf("https://selvan.test/activities/42"), routed)
    }
}
