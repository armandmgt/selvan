package fr.armandmgt.selvan.features.activities

import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.channels.BufferOverflow
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharedFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asSharedFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch

/**
 * Hands a URL to the tab's Hotwire navigator (ADR 0007). A native screen never
 * builds the next screen itself; tests assert the URLs with a fake.
 */
fun interface UrlRouter {
    fun route(url: String)
}

enum class ListPhase { Loading, Content, Empty, Error }

data class ActivitiesListState(
    val phase: ListPhase = ListPhase.Loading,
    val items: List<ActivitySummary> = emptyList(),
    val nextPage: String? = null,
    /** A pull-to-refresh is in flight (drives the pull indicator). */
    val pulling: Boolean = false,
    /** The following page is being fetched. */
    val loadingMore: Boolean = false,
)

/**
 * The Activités list screen model. Every refetch trigger lives here, so the
 * lifecycle rules are JVM-testable:
 *
 * - [onAppeared]: the screen is visible again (first show, back, modal dismiss,
 *   tab switch, app foreground while visible). Refetches without a spinner.
 * - [onPullToRefresh], [onTabReselected] (also scrolls to top), [onRetry].
 *
 * A refetch replaces the loaded pages with a fresh first page; if it fails while
 * rows are showing, the rows stay. Refetches don't stack: one in flight absorbs
 * the others, and it cancels a paging fetch (whose cursor it would invalidate).
 */
class ActivitiesListModel(
    private val api: ActivitiesApi,
    private val router: UrlRouter,
    private val scope: CoroutineScope,
    baseUrl: String,
) {
    private val activitiesUrl = baseUrl.trimEnd('/') + "/activities"
    private val _state = MutableStateFlow(ActivitiesListState())
    val state: StateFlow<ActivitiesListState> = _state.asStateFlow()

    private val _scrollToTop = MutableSharedFlow<Unit>(extraBufferCapacity = 1, onBufferOverflow = BufferOverflow.DROP_OLDEST)
    val scrollToTop: SharedFlow<Unit> = _scrollToTop.asSharedFlow()

    private var refetchJob: Job? = null
    private var moreJob: Job? = null

    fun onAppeared() = refetch(pull = false)

    fun onPullToRefresh() = refetch(pull = true)

    fun onTabReselected() {
        _scrollToTop.tryEmit(Unit)
        refetch(pull = false)
    }

    fun onRetry() = refetch(pull = false)

    fun onRowTapped(activity: ActivitySummary) {
        router.route("$activitiesUrl/${activity.id}")
    }

    /** Fetches the following page and appends it. A no-op on the last page or while fetching. */
    fun loadMore() {
        val current = _state.value
        val cursor = current.nextPage ?: return
        if (current.loadingMore || refetchJob?.isActive == true) return
        _state.update { it.copy(loadingMore = true) }
        moreJob = scope.launch {
            try {
                val page = api.page(cursor)
                _state.update { s ->
                    val known = s.items.mapTo(HashSet()) { it.id }
                    s.copy(items = s.items + page.activities.filter { it.id !in known }, nextPage = page.nextPage, loadingMore = false)
                }
            } catch (e: CancellationException) {
                throw e
            } catch (_: Exception) {
                // Keep the rows and the cursor: scrolling again retries.
                _state.update { it.copy(loadingMore = false) }
            }
        }
    }

    private fun refetch(pull: Boolean) {
        if (refetchJob?.isActive == true) {
            if (pull) _state.update { it.copy(pulling = true) }
            return
        }
        moreJob?.cancel()
        _state.update {
            it.copy(
                loadingMore = false,
                pulling = pull,
                phase = if (it.items.isEmpty()) ListPhase.Loading else it.phase,
            )
        }
        refetchJob = scope.launch {
            try {
                val page = api.page(null)
                _state.value = ActivitiesListState(
                    phase = if (page.activities.isEmpty()) ListPhase.Empty else ListPhase.Content,
                    items = page.activities,
                    nextPage = page.nextPage,
                )
            } catch (e: CancellationException) {
                throw e
            } catch (_: Exception) {
                _state.update {
                    it.copy(phase = if (it.items.isEmpty()) ListPhase.Error else it.phase, pulling = false)
                }
            }
        }
    }
}
