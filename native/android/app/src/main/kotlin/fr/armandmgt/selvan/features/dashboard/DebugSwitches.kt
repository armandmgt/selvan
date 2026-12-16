package fr.armandmgt.selvan.features.dashboard

import android.content.Context
import fr.armandmgt.selvan.BuildConfig
import java.io.File

/**
 * Debug-only switches. Per the build sequencing for store v1, a native screen
 * stays unwired in the served path configuration until its last section has
 * landed on both platforms, so only Debug builds can map `/` to it.
 *
 * Turn it on (the app must be Debug, then restarted):
 * `adb shell run-as fr.armandmgt.selvan touch files/native_dashboard`;
 * off: `adb shell run-as fr.armandmgt.selvan rm files/native_dashboard`.
 */
object DebugSwitches {
    /** The bundled path configuration that adds the `^/$` → native dashboard rule. */
    const val NATIVE_DASHBOARD_CONFIG = "json/path-configuration-native-dashboard.json"

    /**
     * Maps `/planned_routes/new` and `/planned_routes/:id/edit` to the native
     * planner: `adb shell run-as fr.armandmgt.selvan touch files/native_planner`
     * (Debug builds, then restart). Off: `rm files/native_planner`.
     */
    fun nativePlanner(context: Context): Boolean =
        BuildConfig.DEBUG && File(context.filesDir, "native_planner").exists()

    fun nativeDashboard(context: Context): Boolean =
        BuildConfig.DEBUG && File(context.filesDir, "native_dashboard").exists()
}
