package app.selvan.features.dashboard

import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch

/** One "sortie à nommer" row's inline form. */
data class Naming(
    val draft: String = "",
    val saving: Boolean = false,
    /** Shown under the row: the 422's `fields.name`, or why the save failed. */
    val error: String? = null,
)

data class DashboardState(
    val dashboard: Dashboard? = null,
    /** A fetch is in flight (first load, reappear or pull-to-refresh). */
    val loading: Boolean = false,
    /** The last fetch failed. Shown full-screen only while there is nothing to show. */
    val error: String? = null,
    /** Opens on Semaine every time; not remembered. */
    val period: PeriodKey = PeriodKey.Week,
    val naming: Map<Long, Naming> = emptyMap(),
    /** Bumped on each re-tap of the active tab; the screen scrolls to the top when it changes. */
    val scrollToTop: Int = 0,
) {
    fun namingFor(id: Long) = naming[id] ?: Naming()
}

/**
 * The Tableau de bord screen model. Plain Kotlin on an injected scope so the
 * refetch rules and the naming flow are JVM-tested without an Activity.
 *
 * Refetch triggers (as on the Activités list): the screen becoming visible
 * again (back, modal dismiss, tab switch, app foreground: all go through
 * [setVisible]), pull-to-refresh, and re-tapping the active tab. Every fetch
 * also refetches the badge.
 */
class DashboardModel(
    private val api: DashboardApi,
    private val badge: NotificationBadge,
    private val scope: CoroutineScope,
) {
    private val _state = MutableStateFlow(DashboardState())
    val state: StateFlow<DashboardState> = _state.asStateFlow()

    private var visible = false
    private var fetchJob: Job? = null

    /** The screen is on screen (resumed, and its tab is the selected one). Becoming visible fetches. */
    fun setVisible(value: Boolean) {
        if (value == visible) return
        visible = value
        if (value) refresh()
    }

    fun onPullToRefresh() = refresh()

    /** Re-tapping the active tab: back to the top, then refetch. */
    fun onTabReselected() {
        _state.update { it.copy(scrollToTop = it.scrollToTop + 1) }
        refresh()
    }

    fun selectPeriod(key: PeriodKey) = _state.update { it.copy(period = key) }

    fun onDraftChanged(id: Long, text: String) = _state.update {
        it.copy(naming = it.naming + (id to it.namingFor(id).copy(draft = text, error = null)))
    }

    /** Enregistrer: on 200 the row leaves locally and the badge refetches; on 422 `fields.name` shows under the row. */
    fun saveName(id: Long) {
        val current = _state.value.namingFor(id)
        if (current.saving) return
        _state.update { it.copy(naming = it.naming + (id to current.copy(saving = true, error = null))) }
        scope.launch {
            when (val result = api.nameActivity(id, current.draft.trim())) {
                is ApiResult.Ok -> {
                    _state.update { state ->
                        state.copy(
                            dashboard = state.dashboard?.let { d ->
                                d.copy(
                                    awaitingName = d.awaitingName.filterNot { it.id == id },
                                    recent = d.recent.map { if (it.id == id) it.copy(name = result.value) else it },
                                )
                            },
                            naming = state.naming - id,
                        )
                    }
                    badge.refresh()
                }
                is ApiResult.Failed -> {
                    val message = nameError(result.failure)
                    _state.update { it.copy(naming = it.naming + (id to it.namingFor(id).copy(saving = false, error = message))) }
                }
            }
        }
    }

    private fun nameError(failure: ApiFailure): String {
        val key = failure.fields["name"]?.firstOrNull()
        return when {
            failure.code == "validation_failed" && key != null -> NAME_ERRORS[key] ?: failure.message
            else -> failure.message.ifBlank { "Impossible d'enregistrer le nom." }
        }
    }

    private fun refresh() {
        fetchJob?.cancel()
        _state.update { it.copy(loading = true) }
        fetchJob = scope.launch {
            when (val result = api.dashboard()) {
                is ApiResult.Ok -> _state.update { it.copy(dashboard = result.value, loading = false, error = null) }
                is ApiResult.Failed -> _state.update { it.copy(loading = false, error = result.failure.message) }
            }
            badge.refresh()
        }
    }

    private companion object {
        val NAME_ERRORS = mapOf(
            "blank" to "Le nom ne peut pas être vide.",
            "too_long" to "Ce nom est trop long.",
        )
    }
}
