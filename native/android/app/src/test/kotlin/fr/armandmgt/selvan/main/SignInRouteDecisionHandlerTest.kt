package fr.armandmgt.selvan.main

import dev.hotwire.navigation.activities.HotwireActivity
import dev.hotwire.navigation.navigator.NavigatorConfiguration
import dev.hotwire.navigation.routing.Router
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.Robolectric
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [35], application = android.app.Application::class)
class SignInRouteDecisionHandlerTest {
    private val base = "http://10.0.2.2:3000"
    private val signedOutPages = setOf("$base/session/new", "$base/users/new")

    private val handler = SignInRouteDecisionHandler(base) { location ->
        if (location in signedOutPages) mapOf("unauthenticated" to true) else emptyMap()
    }

    private val login = NavigatorConfiguration(LoginActivity.NAVIGATOR, "$base/session/new", 0)
    private val dashboard = NavigatorConfiguration("dashboard", "$base/", 0)

    class FakeLogin : HotwireActivity(), SignInHost {
        var signIns = 0
        override fun navigatorConfigurations() = emptyList<NavigatorConfiguration>()
        override fun signInPastLogin() { signIns++ }
    }

    @Test
    fun `a page past the auth wall is cancelled in the login screen and starts the sign-in`() {
        val activity = Robolectric.buildActivity(FakeLogin::class.java).get()

        assertTrue(handler.matches("$base/", login))
        assertEquals(Router.Decision.CANCEL, handler.handle("$base/", login, activity))
        assertEquals(1, activity.signIns)
    }

    @Test
    fun `a signed-out page navigates normally inside the login screen`() {
        assertFalse(handler.matches("$base/session/new", login))
        assertFalse(handler.matches("$base/users/new", login))
    }

    @Test
    fun `the tab shell's navigators are left alone`() {
        assertFalse(handler.matches("$base/", dashboard))
        assertFalse(handler.matches("$base/activities", dashboard))
    }

    @Test
    fun `other sites are left to the browser handlers`() {
        assertFalse(handler.matches("https://www.strava.com/", login))
    }
}
