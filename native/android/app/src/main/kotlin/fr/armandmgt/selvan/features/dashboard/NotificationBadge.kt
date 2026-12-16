package fr.armandmgt.selvan.features.dashboard

import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch

/**
 * The count on the Tableau de bord tab: activities awaiting a name plus
 * components past their service interval (`GET /notifications.json`).
 *
 * It refetches on app foreground and whenever a native tab root refetches
 * ([refresh]); Hotwire pages keep setting it over the bridge ([set]). A failed
 * fetch keeps the last count rather than blanking the badge.
 */
class NotificationBadge(
    private val api: DashboardApi,
    private val scope: CoroutineScope,
) {
    private val _count = MutableStateFlow(0)
    val count: StateFlow<Int> = _count.asStateFlow()

    private var job: Job? = null

    fun refresh() {
        job?.cancel()
        job = scope.launch {
            val result = api.notifications()
            if (result is ApiResult.Ok) _count.value = result.value.total
        }
    }

    fun onAppForeground() = refresh()

    /** The bridge's `notification-count` message from a Hotwire page. */
    fun set(count: Int) {
        _count.value = count.coerceAtLeast(0)
    }

}
