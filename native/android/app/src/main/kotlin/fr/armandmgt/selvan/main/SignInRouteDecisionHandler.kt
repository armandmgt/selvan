package fr.armandmgt.selvan.main

import android.net.Uri
import dev.hotwire.core.config.Hotwire
import dev.hotwire.navigation.activities.HotwireActivity
import dev.hotwire.navigation.navigator.NavigatorConfiguration
import dev.hotwire.navigation.routing.Router
import fr.armandmgt.selvan.BuildConfig

/** The login screen: signs in instead of rendering a page past the auth wall. */
interface SignInHost {
    fun signInPastLogin()
}

/**
 * Mirror of the iOS shell's unauthenticated-navigator handling. In the login
 * screen, a proposal to a page the path configuration doesn't mark
 * `unauthenticated` means sign-in succeeded (e.g. the redirect to `/` or a
 * `return_to`): cancel it and let [LoginActivity] exchange the cookie, so the
 * tabs appear without the web dashboard rendering behind the login screen.
 *
 * Must be registered ahead of [dev.hotwire.navigation.routing.AppNavigationRouteDecisionHandler].
 */
class SignInRouteDecisionHandler(
    baseUrl: String = BuildConfig.BASE_URL,
    private val properties: (String) -> Map<String, Any> = { Hotwire.config.pathConfiguration.properties(it) },
) : Router.RouteDecisionHandler {
    override val name = "sign-in"

    private val appHost = Uri.parse(baseUrl).authority

    override fun matches(location: String, configuration: NavigatorConfiguration): Boolean =
        configuration.name == LoginActivity.NAVIGATOR &&
            Uri.parse(location).authority == appHost &&
            properties(location)["unauthenticated"] as? Boolean != true

    override fun handle(
        location: String,
        configuration: NavigatorConfiguration,
        activity: HotwireActivity,
    ): Router.Decision {
        val login = activity as? SignInHost ?: return Router.Decision.NAVIGATE
        login.signInPastLogin()
        return Router.Decision.CANCEL
    }
}
