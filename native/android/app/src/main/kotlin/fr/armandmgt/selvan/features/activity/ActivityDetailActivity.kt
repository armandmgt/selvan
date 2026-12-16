package fr.armandmgt.selvan.features.activity

import android.content.Context
import android.content.Intent
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.ui.Modifier
import androidx.lifecycle.lifecycleScope
import dev.hotwire.core.config.Hotwire
import fr.armandmgt.selvan.BuildConfig
import fr.armandmgt.selvan.SelvanApplication
import fr.armandmgt.selvan.main.MainActivity
import fr.armandmgt.selvan.ui.theme.SelvanTheme

/**
 * The native activity detail: header, metrics, map, elevation profile, efforts
 * and actions. Started by [ActivityDetailRouteDecisionHandler].
 */
class ActivityDetailActivity : ComponentActivity() {
    private lateinit var controller: ActivityDetailController

    override fun onCreate(savedInstanceState: Bundle?) {
        enableEdgeToEdge()
        super.onCreate(savedInstanceState)
        val id = intent.getLongExtra(EXTRA_ACTIVITY_ID, -1L)
        val client = (application as SelvanApplication).authSession.client
        val api = ActivityApi(client, BuildConfig.BASE_URL)
        controller = ActivityDetailController(
            id = id,
            scope = lifecycleScope,
            load = api::load,
            api = HttpActivityActionsApi(client, BuildConfig.BASE_URL),
            router = ActivityRouter(::openPath),
            share = ::shareLink,
            finish = ::finish,
        )
        setContent {
            SelvanTheme {
                ActivityDetailScreen(
                    state = controller.state,
                    mapSlot = { map, modifier -> MapLibreActivityMap(map, modifier) },
                    onGearClick = ::openGear,
                    router = ActivityRouter(::openPath),
                    onRetry = { controller.reload() },
                    actions = controller,
                    confirmation = controller.confirmation,
                    message = controller.message,
                    modifier = Modifier.safeDrawingPadding(),
                )
            }
        }
        controller.reload()
    }

    /** Coming back from the edit modal refetches the detail. */
    override fun onResume() {
        super.onResume()
        controller.onResumed()
    }

    /** The system share sheet with the signed share URL. */
    private fun shareLink(url: String) {
        val send = Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT, url)
        startActivity(Intent.createChooser(send, null))
    }

    /** The gear page stays a Hotwire page: hand its URL to the tabs' navigator. */
    private fun openGear(gear: GearLine) = openPath(gear.path())

    private fun openPath(path: String) {
        startActivity(
            Intent(this, MainActivity::class.java)
                .putExtra(MainActivity.EXTRA_ROUTE_URL, BuildConfig.BASE_URL + path),
        )
    }

    companion object {
        const val EXTRA_ACTIVITY_ID = "activity_id"

        fun intent(context: Context, id: Long) =
            Intent(context, ActivityDetailActivity::class.java).putExtra(EXTRA_ACTIVITY_ID, id)
    }
}
