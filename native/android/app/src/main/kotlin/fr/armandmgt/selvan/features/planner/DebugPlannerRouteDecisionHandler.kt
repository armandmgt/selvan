package fr.armandmgt.selvan.features.planner

import android.content.Context
import android.net.Uri
import dev.hotwire.navigation.activities.HotwireActivity
import dev.hotwire.navigation.navigator.NavigatorConfiguration
import dev.hotwire.navigation.routing.Router
import fr.armandmgt.selvan.features.dashboard.DebugSwitches

/**
 * Debug builds only: maps `/planned_routes/new` and `/planned_routes/:id/edit`
 * to the native planner (a full-screen modal over the tabs) when
 * [DebugSwitches.nativePlanner] is on. The Parcours FAB and the Hotwire
 * Itinéraires list and detail all reach it by routing those URLs. The served
 * path configuration never wires it (#39); release builds do not register this
 * handler.
 */
class DebugPlannerRouteDecisionHandler(private val context: Context) : Router.RouteDecisionHandler {
    override val name = "debug-native-planner"

    override fun matches(location: String, configuration: NavigatorConfiguration): Boolean =
        DebugSwitches.nativePlanner(context) && target(location) != null

    override fun handle(
        location: String,
        configuration: NavigatorConfiguration,
        activity: HotwireActivity,
    ): Router.Decision {
        val intent = when (val t = target(location) ?: return Router.Decision.NAVIGATE) {
            is Target.New -> PlannerActivity.intent(activity, t.sport)
            is Target.Edit -> PlannerActivity.editIntent(activity, t.id)
        }
        activity.startActivity(intent)
        return Router.Decision.CANCEL
    }

    sealed interface Target {
        data class New(val sport: String?) : Target
        data class Edit(val id: Long) : Target
    }

    companion object {
        private val NEW_PATH = Regex("^/planned_routes/new/?$")
        private val EDIT_PATH = Regex("^/planned_routes/(\\d+)/edit/?$")

        /** What a location opens in the planner, or null for every other `/planned_routes` page. */
        fun target(location: String): Target? {
            val uri = Uri.parse(location)
            val path = uri.path.orEmpty()
            if (NEW_PATH.matches(path)) return Target.New(uri.getQueryParameter("sport"))
            return EDIT_PATH.matchEntire(path)?.groupValues?.get(1)?.toLongOrNull()?.let(Target::Edit)
        }
    }
}
