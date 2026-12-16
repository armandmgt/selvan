package fr.armandmgt.velo.features.planner

import android.net.Uri
import dev.hotwire.core.config.Hotwire
import dev.hotwire.navigation.activities.HotwireActivity
import dev.hotwire.navigation.navigator.NavigatorConfiguration
import dev.hotwire.navigation.routing.Router

/**
 * Starts the native planner, a full-screen Activity over the tabs, for the
 * `/planned_routes/new` and `/planned_routes/:id/edit` locations the path
 * configuration marks `native_screen: planner` (`android_v4` on). The Parcours
 * FAB and the Hotwire Itinéraires list and detail all reach it by routing
 * those URLs.
 *
 * Must be registered ahead of the tab routing and
 * [dev.hotwire.navigation.routing.AppNavigationRouteDecisionHandler].
 */
class PlannerRouteDecisionHandler(
    private val properties: (String) -> Map<String, Any> = { Hotwire.config.pathConfiguration.properties(it) },
) : Router.RouteDecisionHandler {
    override val name = "native-planner"

    override fun matches(location: String, configuration: NavigatorConfiguration): Boolean =
        target(location) != null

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

    /** What [location] opens in the planner, or null when it stays on the web. */
    fun target(location: String): Target? =
        if (properties(location)[NATIVE_SCREEN] == SCREEN) targetOf(location) else null

    sealed interface Target {
        data class New(val sport: String?) : Target
        data class Edit(val id: Long) : Target
    }

    companion object {
        const val NATIVE_SCREEN = "native_screen"
        const val SCREEN = "planner"
        private val NEW_PATH = Regex("^/planned_routes/new/?$")
        private val EDIT_PATH = Regex("^/planned_routes/(\\d+)/edit/?$")

        private fun targetOf(location: String): Target? {
            val uri = Uri.parse(location)
            val path = uri.path.orEmpty()
            if (NEW_PATH.matches(path)) return Target.New(uri.getQueryParameter("sport"))
            return EDIT_PATH.matchEntire(path)?.groupValues?.get(1)?.toLongOrNull()?.let(Target::Edit)
        }
    }
}
