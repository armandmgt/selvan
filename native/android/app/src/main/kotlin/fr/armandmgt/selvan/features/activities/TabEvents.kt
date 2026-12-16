package fr.armandmgt.selvan.features.activities

import kotlinx.coroutines.channels.BufferOverflow
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.SharedFlow
import kotlinx.coroutines.flow.asSharedFlow

/**
 * What the tab host tells native tab-root screens. A tab switch only toggles
 * its navigator host's visibility, so fragment lifecycles never see it.
 */
sealed interface TabEvent {
    val tab: String

    /** The tab was switched to. */
    data class Selected(override val tab: String) : TabEvent

    /** The already-selected tab was tapped again. */
    data class Reselected(override val tab: String) : TabEvent
}

object TabEvents {
    private val _events = MutableSharedFlow<TabEvent>(extraBufferCapacity = 8, onBufferOverflow = BufferOverflow.DROP_OLDEST)
    val events: SharedFlow<TabEvent> = _events.asSharedFlow()

    fun selected(tab: String) {
        _events.tryEmit(TabEvent.Selected(tab))
    }

    fun reselected(tab: String) {
        _events.tryEmit(TabEvent.Reselected(tab))
    }
}
