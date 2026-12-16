package fr.armandmgt.selvan.features.activity

import android.net.Uri
import dev.hotwire.core.config.Hotwire
import dev.hotwire.navigation.activities.HotwireActivity
import dev.hotwire.navigation.navigator.NavigatorConfiguration
import dev.hotwire.navigation.routing.Router

/**
 * Starts the native detail for the `/activities/:id` locations the path
 * configuration marks `native_screen: activity_detail` (`android_v3` on). The
 * detail is an Activity of its own rather than a fragment destination, so it is
 * routed here instead of through a `uri`.
 *
 * Must be registered ahead of the tab routing and
 * [dev.hotwire.navigation.routing.AppNavigationRouteDecisionHandler].
 */
class ActivityDetailRouteDecisionHandler(
    private val properties: (String) -> Map<String, Any> = { Hotwire.config.pathConfiguration.properties(it) },
) : Router.RouteDecisionHandler {
    override val name = "native-activity-detail"

    override fun matches(location: String, configuration: NavigatorConfiguration): Boolean =
        activityId(location) != null

    override fun handle(
        location: String,
        configuration: NavigatorConfiguration,
        activity: HotwireActivity,
    ): Router.Decision {
        val id = activityId(location) ?: return Router.Decision.NAVIGATE
        activity.startActivity(ActivityDetailActivity.intent(activity, id))
        return Router.Decision.CANCEL
    }

    /** The activity to open natively, or null when [location] stays on the web. */
    fun activityId(location: String): Long? =
        if (properties(location)[NATIVE_SCREEN] == SCREEN) idOf(location) else null

    companion object {
        const val NATIVE_SCREEN = "native_screen"
        const val SCREEN = "activity_detail"
        private val DETAIL_PATH = Regex("^/activities/(\\d+)/?$")

        /** The id of an `/activities/:id` location, or null for anything else (`/new`, `/edit`, the index…). */
        fun idOf(location: String): Long? =
            DETAIL_PATH.matchEntire(Uri.parse(location).path.orEmpty())?.groupValues?.get(1)?.toLongOrNull()
    }
}
