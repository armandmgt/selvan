package fr.armandmgt.selvan.features.planner

import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Bundle
import android.provider.OpenableColumns
import androidx.activity.ComponentActivity
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.ui.platform.LocalDensity
import androidx.lifecycle.lifecycleScope
import fr.armandmgt.selvan.BuildConfig
import fr.armandmgt.selvan.SelvanApplication
import fr.armandmgt.selvan.main.MainActivity
import fr.armandmgt.selvan.ui.theme.SelvanTheme
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import okhttp3.HttpUrl.Companion.toHttpUrl
import java.io.ByteArrayOutputStream
import java.io.InputStream

/**
 * The native route planner: a map, the editing handles and the bottom sheet.
 * Opened with no extras it plans a new route (`EXTRA_SPORT` preselects the
 * sport); with [EXTRA_ROUTE_ID] it edits that route from its stored geometry.
 * A save hands the new route's Hotwire page to the tabs' navigator.
 *
 * Reached only through [DebugPlannerRouteDecisionHandler] until the screen is
 * on both platforms (build sequencing, #39).
 */
class PlannerActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        enableEdgeToEdge()
        super.onCreate(savedInstanceState)
        val auth = (application as SelvanApplication).authSession
        val routeId = intent.getLongExtra(EXTRA_ROUTE_ID, NO_ROUTE).takeIf { it != NO_ROUTE }
        val sport = intent.getStringExtra(EXTRA_SPORT)?.takeIf { s -> PLANNER_SPORTS.any { it.first == s } } ?: DEFAULT_SPORT
        setContent {
            SelvanTheme {
                val scope = rememberCoroutineScope()
                val model = remember {
                    val api = PlannerApi(auth.client, BuildConfig.BASE_URL.toHttpUrl())
                    PlannerModel(scope, api, sport = sport, store = api)
                }
                LaunchedEffect(Unit) { routeId?.let(model::open) }
                val projection = remember { MapLibreProjection() }
                val picker = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { uri ->
                    if (uri != null) importFrom(uri, model)
                }
                val peekPx = with(LocalDensity.current) { PlannerSheetDefaults.PeekHeight.roundToPx() }
                PlannerScaffold(
                    model = model,
                    projection = projection,
                    cameraTick = { projection.tick },
                    onClose = ::finish,
                    onPickGpx = { picker.launch(arrayOf("*/*")) },
                    onSaved = ::showSaved,
                    showSummary = BuildConfig.DEBUG,
                ) { state, onTap, onLongPress ->
                    PlannerMapView(
                        state = state,
                        projection = projection,
                        onTap = onTap,
                        onLongPress = onLongPress,
                        onFitHandled = model::fitHandled,
                        bottomInsetPx = peekPx,
                    )
                }
            }
        }
    }

    /** Reads the picked file off the main thread and hands it to the model; the server checks the rest. */
    private fun importFrom(uri: Uri, model: PlannerModel) {
        lifecycleScope.launch {
            val picked = withContext(Dispatchers.IO) {
                runCatching {
                    val bytes = contentResolver.openInputStream(uri)?.use { readCapped(it, MAX_GPX_BYTES) }
                    bytes to displayName(uri)
                }.getOrNull()
            }
            val bytes = picked?.first
            val name = picked?.second
            when {
                picked == null || name == null -> model.reportImportError("Impossible de lire ce fichier.")
                bytes == null -> model.reportImportError("Ce fichier est trop volumineux (5 Mo maximum).")
                else -> model.importGpx(name, bytes)
            }
        }
    }

    private fun displayName(uri: Uri): String =
        contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { cursor ->
            if (cursor.moveToFirst()) cursor.getString(0) else null
        } ?: uri.lastPathSegment ?: "import.gpx"

    /** The Hotwire route detail stays a web page: hand its URL to the tabs' navigator, then leave. */
    private fun showSaved(id: Long) {
        startActivity(
            Intent(this, MainActivity::class.java)
                .putExtra(MainActivity.EXTRA_ROUTE_URL, "${BuildConfig.BASE_URL}/planned_routes/$id"),
        )
        finish()
    }

    companion object {
        const val EXTRA_ROUTE_ID = "route_id"
        const val EXTRA_SPORT = "sport"
        private const val NO_ROUTE = -1L

        /** The server rejects larger files too (`gpx_too_large`); reading stops here instead of filling memory. */
        const val MAX_GPX_BYTES = 5 * 1024 * 1024

        /** A new route, optionally with a preselected [sport]. */
        fun intent(context: Context, sport: String? = null): Intent =
            Intent(context, PlannerActivity::class.java).apply { sport?.let { putExtra(EXTRA_SPORT, it) } }

        /** Edit the stored route [routeId]. */
        fun editIntent(context: Context, routeId: Long): Intent =
            Intent(context, PlannerActivity::class.java).putExtra(EXTRA_ROUTE_ID, routeId)

        /** Reads at most [max] bytes; null when the stream has more. */
        fun readCapped(input: InputStream, max: Int): ByteArray? {
            val out = ByteArrayOutputStream()
            val buffer = ByteArray(8192)
            while (true) {
                val n = input.read(buffer)
                if (n < 0) break
                if (out.size() + n > max) return null
                out.write(buffer, 0, n)
            }
            return out.toByteArray()
        }
    }
}
