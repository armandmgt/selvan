package fr.armandmgt.selvan.features.dashboard

import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.SharedFlow
import kotlinx.coroutines.flow.asSharedFlow

/**
 * "The user tapped the tab that is already selected": the tab bar publishes the
 * tab's name, and a native tab root reacts (scroll to top and refetch).
 */
object TabReselections {
    private val _events = MutableSharedFlow<String>(extraBufferCapacity = 1)
    val events: SharedFlow<String> = _events.asSharedFlow()

    fun publish(tabName: String) {
        _events.tryEmit(tabName)
    }
}
