package fr.armandmgt.selvan.features.activity

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import fr.armandmgt.selvan.features.dashboard.ApiResult
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.launch

/** A native confirm waiting for the user's answer. */
sealed interface Confirmation {
    val title: String
    val confirmLabel: String

    data object DeleteActivity : Confirmation {
        override val title = "Supprimer cette activité ? Cette action est irréversible."
        override val confirmLabel = "Supprimer"
    }

    data class RemoveEffort(val effort: EffortRow) : Confirmation {
        override val title = "Retirer cet effort de vos records ?"
        override val confirmLabel = "Retirer"
    }

    data class RestoreEffort(val effort: EffortRow) : Confirmation {
        override val title = "Rétablir cet effort dans vos records ?"
        override val confirmLabel = "Rétablir"
    }
}

/** What the detail screen can ask for; the controller implements it, tests and snapshots use [None]. */
interface ActivityDetailActions {
    fun onShare()
    fun onVisibility(visibility: Visibility)
    fun onModify()
    fun onDeleteRequested()
    fun onEffortActionRequested(effort: EffortRow)
    fun onConfirm()
    fun onDismissConfirm()
    fun onDismissMessage()

    object None : ActivityDetailActions {
        override fun onShare() = Unit
        override fun onVisibility(visibility: Visibility) = Unit
        override fun onModify() = Unit
        override fun onDeleteRequested() = Unit
        override fun onEffortActionRequested(effort: EffortRow) = Unit
        override fun onConfirm() = Unit
        override fun onDismissConfirm() = Unit
        override fun onDismissMessage() = Unit
    }
}

/**
 * The detail screen's model: owns the loaded state and every action (visibility,
 * Modifier, Supprimer, Retirer / Rétablir, share). Each action calls its endpoint,
 * then updates [state]; a failed call leaves the state alone and sets [message]
 * to the envelope's French `message`.
 *
 * Side effects go through callbacks so the model has no Android dependency:
 * [share] opens the system share sheet, [router] pushes Hotwire pages, [finish]
 * pops to the Activités list.
 */
class ActivityDetailController(
    private val id: Long,
    private val scope: CoroutineScope,
    private val load: suspend (Long) -> ActivityLoad,
    private val api: ActivityActionsApi,
    private val router: ActivityRouter,
    private val share: (String) -> Unit,
    private val finish: () -> Unit,
) : ActivityDetailActions {
    var state: ActivityDetailState by mutableStateOf(ActivityDetailState.Loading)
        private set

    /** An error to show, from the last failed action. */
    var message: String? by mutableStateOf(null)
        private set

    var confirmation: Confirmation? by mutableStateOf(null)
        private set

    /** Set when Modifier opened the edit form, so the next resume refetches. */
    private var editOpened = false

    /** The first load, a retry and every refetch. [silent] keeps the content on screen meanwhile. */
    fun reload(silent: Boolean = false) {
        scope.launch { fetch(silent) }
    }

    private suspend fun fetch(silent: Boolean) {
        if (!silent || state !is ActivityDetailState.Loaded) state = ActivityDetailState.Loading
        when (val result = load(id)) {
            is ActivityLoad.Loaded ->
                state = ActivityDetailState.Loaded(ActivityDetailModel.from(result.document, result.streams))
            ActivityLoad.NotFound -> state = ActivityDetailState.NotFound
            // A refetch after a write keeps the screen it has; only a first load shows the error.
            ActivityLoad.Failed -> if (!silent || state !is ActivityDetailState.Loaded) state = ActivityDetailState.Failed
        }
    }

    /** Called when the screen comes back to the front: the edit modal was dismissed, so refetch. */
    fun onResumed() {
        if (!editOpened) return
        editOpened = false
        reload(silent = true)
    }

    private val model: ActivityDetailModel? get() = (state as? ActivityDetailState.Loaded)?.model

    override fun onShare() {
        model?.shareUrl?.takeIf { model?.canShare == true }?.let(share)
    }

    override fun onVisibility(visibility: Visibility) {
        val current = model ?: return
        if (visibility == current.visibility) return
        scope.launch {
            when (val result = api.setVisibility(id, visibility)) {
                is ApiResult.Ok -> {
                    val update = result.value
                    state = ActivityDetailState.Loaded(
                        current.withVisibility(Visibility.fromWire(update.visibility), update.shareUrl),
                    )
                }
                is ApiResult.Failed -> message = result.failure.message
            }
        }
    }

    override fun onModify() {
        editOpened = true
        router.push("/activities/$id/edit")
    }

    override fun onDeleteRequested() {
        confirmation = Confirmation.DeleteActivity
    }

    override fun onEffortActionRequested(effort: EffortRow) {
        if (effort.kind != EffortRow.Kind.Best) return
        confirmation = if (effort.removed) Confirmation.RestoreEffort(effort) else Confirmation.RemoveEffort(effort)
    }

    override fun onDismissConfirm() {
        confirmation = null
    }

    override fun onDismissMessage() {
        message = null
    }

    override fun onConfirm() {
        val pending = confirmation ?: return
        confirmation = null
        scope.launch {
            when (pending) {
                Confirmation.DeleteActivity -> when (val result = api.delete(id)) {
                    is ApiResult.Ok -> finish()
                    is ApiResult.Failed -> message = result.failure.message
                }
                is Confirmation.RemoveEffort -> effortCall(api.removeBestEffort(pending.effort.id))
                is Confirmation.RestoreEffort -> effortCall(api.restoreBestEffort(pending.effort.id))
            }
        }
    }

    /** Ranks of the other efforts move when one is removed, so refetch rather than patch the row. */
    private suspend fun effortCall(result: ApiResult<Unit>) {
        when (result) {
            is ApiResult.Ok -> fetch(silent = true)
            is ApiResult.Failed -> message = result.failure.message
        }
    }
}
