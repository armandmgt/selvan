package fr.armandmgt.selvan

import android.app.Application
import dev.hotwire.core.bridge.BridgeComponentFactory
import dev.hotwire.core.bridge.KotlinXJsonConverter
import dev.hotwire.core.config.Hotwire
import dev.hotwire.core.turbo.config.PathConfiguration
import dev.hotwire.navigation.config.defaultFragmentDestination
import dev.hotwire.navigation.config.registerBridgeComponents
import dev.hotwire.navigation.config.registerFragmentDestinations
import dev.hotwire.navigation.config.registerRouteDecisionHandlers
import dev.hotwire.navigation.routing.AppNavigationRouteDecisionHandler
import dev.hotwire.navigation.routing.BrowserTabRouteDecisionHandler
import dev.hotwire.navigation.routing.SystemNavigationRouteDecisionHandler
import fr.armandmgt.selvan.auth.AuthSession
import fr.armandmgt.selvan.auth.FileTokenStore
import fr.armandmgt.selvan.auth.KeystoreTokenCipher
import fr.armandmgt.selvan.auth.WebViewCookieSource
import fr.armandmgt.selvan.bridge.AuthenticationComponent
import fr.armandmgt.selvan.bridge.NavbarButtonsComponent
import fr.armandmgt.selvan.bridge.NotificationCountComponent
import fr.armandmgt.selvan.bridge.RecordingReviewComponent
import fr.armandmgt.selvan.features.activity.ActivityDetailRouteDecisionHandler
import fr.armandmgt.selvan.features.activities.ActivitiesListFragment
import fr.armandmgt.selvan.features.dashboard.DashboardFragment
import fr.armandmgt.selvan.features.dashboard.DebugSwitches
import fr.armandmgt.selvan.features.dashboard.HttpDashboardApi
import fr.armandmgt.selvan.features.dashboard.NotificationBadge
import fr.armandmgt.selvan.features.planner.DebugPlannerRouteDecisionHandler
import fr.armandmgt.selvan.features.web.WebFragment
import fr.armandmgt.selvan.main.FileDownloadRouteDecisionHandler
import fr.armandmgt.selvan.main.SignInRouteDecisionHandler
import fr.armandmgt.selvan.main.SignOutRouteDecisionHandler
import fr.armandmgt.selvan.main.TabRouteDecisionHandler
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import java.io.File

class SelvanApplication : Application() {
    /** The bearer token and the one HTTP client every native screen uses. */
    lateinit var authSession: AuthSession
        private set

    /** Reads and writes of the native Tableau de bord, through the shared client. */
    val dashboardApi by lazy { HttpDashboardApi(authSession.client, BuildConfig.BASE_URL) }

    /** The count on the Tableau de bord tab; see [NotificationBadge]. */
    val notificationBadge by lazy {
        NotificationBadge(dashboardApi, CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate))
    }

    override fun onCreate() {
        super.onCreate()
        authSession = AuthSession(
            baseUrl = BuildConfig.BASE_URL,
            store = FileTokenStore(File(filesDir, "native_token.bin"), KeystoreTokenCipher()),
            cookies = WebViewCookieSource(),
            build = BuildConfig.VERSION_CODE,
        )
        configureHotwire()
    }

    private fun configureHotwire() {
        // Load the path configuration from the server, falling back to the copy
        // bundled in assets for the first launch / offline starts.
        Hotwire.loadPathConfiguration(
            context = this,
            location = if (DebugSwitches.nativeDashboard(this)) {
                // Debug only: bundled rules that map `/` to the native dashboard, no remote fetch.
                PathConfiguration.Location(assetFilePath = DebugSwitches.NATIVE_DASHBOARD_CONFIG)
            } else {
                PathConfiguration.Location(
                    assetFilePath = "json/path-configuration.json",
                    remoteFileUrl = "${BuildConfig.BASE_URL}/configurations/android_v3"
                )
            }
        )

        // Every URL routes to the web fragment unless a rule says otherwise.
        Hotwire.defaultFragmentDestination = WebFragment::class
        Hotwire.registerFragmentDestinations(WebFragment::class, ActivitiesListFragment::class, DashboardFragment::class)

        // Native counterparts to the web's bridge Stimulus controllers.
        Hotwire.registerBridgeComponents(
            BridgeComponentFactory("authentication", ::AuthenticationComponent),
            BridgeComponentFactory("navbar-buttons", ::NavbarButtonsComponent),
            BridgeComponentFactory("notification-count", ::NotificationCountComponent),
            BridgeComponentFactory("recording-review", ::RecordingReviewComponent),
        )

        // Replaces the library defaults; the custom handlers run first so they
        // intercept before AppNavigation hands a location to in-app routing:
        // ActivityDetail starts the native detail wherever it is linked from, SignIn turns the login screen's redirect past the auth wall into a
        // switch to the tabs, SignOut swaps back to LoginActivity on /session/new, FileDownload
        // diverts file exports (e.g. GPX) to the system DownloadManager instead
        // of a web destination that can't render the attachment, and TabRouting
        // switches to the tab that owns a section before routing there.
        // Debug builds also get the native route planner switch (#83).
        Hotwire.registerRouteDecisionHandlers(
            ActivityDetailRouteDecisionHandler(),
            *listOfNotNull(
                DebugPlannerRouteDecisionHandler(this).takeIf { BuildConfig.DEBUG },
            ).toTypedArray(),
            SignInRouteDecisionHandler(),
            SignOutRouteDecisionHandler(),
            FileDownloadRouteDecisionHandler(),
            TabRouteDecisionHandler(),
            AppNavigationRouteDecisionHandler(),
            BrowserTabRouteDecisionHandler(),
            SystemNavigationRouteDecisionHandler(),
        )

        // The "Hotwire Native" marker the prefix produces is what turbo-rails'
        // `hotwire_native_app?` keys on to hide the web navbar and load native.css.
        Hotwire.config.applicationUserAgentPrefix = "Selvan Android;"
        Hotwire.config.debugLoggingEnabled = BuildConfig.DEBUG
        Hotwire.config.webViewDebuggingEnabled = BuildConfig.DEBUG
        Hotwire.config.jsonConverter = KotlinXJsonConverter()
    }
}
