package fr.armandmgt.selvan.main

import android.os.Bundle
import android.view.View
import androidx.activity.enableEdgeToEdge
import androidx.core.view.isVisible
import androidx.lifecycle.lifecycleScope
import dev.hotwire.navigation.activities.HotwireActivity
import dev.hotwire.navigation.navigator.NavigatorConfiguration
import dev.hotwire.navigation.util.applyDefaultImeWindowInsets
import fr.armandmgt.selvan.BuildConfig
import fr.armandmgt.selvan.R
import fr.armandmgt.selvan.SelvanApplication
import kotlinx.coroutines.launch

/**
 * Unauthenticated root. Mirrors the iOS shell's `unauthenticatedNavigator`:
 * a single Hotwire fragment that starts at `/session/new`. Once sign-in
 * succeeds, [SignInRouteDecisionHandler] cancels the redirect past the auth
 * wall and calls [signInPastLogin]. The `bridge--authentication` "connect"
 * ([fr.armandmgt.selvan.bridge.AuthenticationComponent]) covers authenticated
 * pages that load without a proposal, e.g. a still-valid cookie redirecting
 * `/session/new` server-side.
 */
class LoginActivity : HotwireActivity(), SignInHost {
    private lateinit var signingIn: View

    override fun onCreate(savedInstanceState: Bundle?) {
        enableEdgeToEdge()
        super.onCreate(savedInstanceState)
        setContentView(R.layout.activity_login)
        findViewById<View>(R.id.login_nav_host).applyDefaultImeWindowInsets()
        signingIn = findViewById(R.id.signing_in)

        // A stored token goes straight to the tabs; a fresh sign-in (or an
        // upgrader whose webview cookie was still valid) lands here once the
        // AuthenticationComponent has exchanged the cookie.
        observeAuthState(
            (application as SelvanApplication).authSession,
            signedOut = AuthDestination.Stay,
            signedIn = AuthDestination.Tabs,
        )
    }

    // On success the auth state swaps this activity for the tabs, so the
    // loading state only has to be removed when the exchange fails.
    override fun signInPastLogin() {
        if (signingIn.isVisible) return
        signingIn.isVisible = true
        lifecycleScope.launch {
            if (!(application as SelvanApplication).authSession.signIn()) signingIn.isVisible = false
        }
    }

    override fun navigatorConfigurations() = listOf(
        NavigatorConfiguration(
            name = NAVIGATOR,
            startLocation = "${BuildConfig.BASE_URL}/session/new",
            navigatorHostId = R.id.login_nav_host
        )
    )

    companion object {
        const val NAVIGATOR = "unauthenticated"
    }
}
