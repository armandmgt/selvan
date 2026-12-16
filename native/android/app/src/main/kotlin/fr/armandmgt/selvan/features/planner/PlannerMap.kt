package fr.armandmgt.selvan.features.planner

import android.graphics.Color
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.Stable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalLifecycleOwner
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.viewinterop.AndroidView
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleEventObserver
import dev.hotwire.core.config.Hotwire
import kotlinx.coroutines.delay
import org.maplibre.android.MapLibre
import org.maplibre.android.camera.CameraUpdateFactory
import org.maplibre.android.geometry.LatLng
import org.maplibre.android.geometry.LatLngBounds
import org.maplibre.android.maps.MapLibreMap
import org.maplibre.android.maps.MapView
import org.maplibre.android.maps.Style
import org.maplibre.android.style.layers.LineLayer
import org.maplibre.android.style.layers.Property
import org.maplibre.android.style.layers.PropertyFactory
import org.maplibre.android.style.sources.GeoJsonSource
import org.maplibre.geojson.Feature
import org.maplibre.geojson.FeatureCollection
import org.maplibre.geojson.LineString
import org.maplibre.geojson.Point

private const val ROUTE_SOURCE = "planner-route"
private const val BAND_SOURCE = "planner-band"
private const val FALLBACK_ACCENT = "#ee7f2b"
private val PARIS = LatLng(48.8566, 2.3522)

/**
 * The map's [Projection], plus a [tick] that changes on every camera frame.
 * The handle overlay reads [tick] while composing, so it re-places the
 * handles each frame without the planner knowing anything about MapLibre.
 */
@Stable
class MapLibreProjection : Projection {
    internal var map by mutableStateOf<MapLibreMap?>(null)
    var tick by mutableIntStateOf(0)
        internal set
    var ready by mutableStateOf(false)
        internal set

    override fun toScreen(coord: Coord): ScreenPoint? =
        map?.projection?.toScreenLocation(LatLng(coord.lat, coord.lng))?.let { ScreenPoint(it.x, it.y) }

    override fun toCoord(point: ScreenPoint): Coord? =
        map?.projection?.fromScreenLocation(android.graphics.PointF(point.x, point.y))?.let { Coord(it.longitude, it.latitude) }
}

/**
 * The full-screen MapLibre map for the planner: basemap from the path
 * configuration, the routed line, and the dashed rubber band. It draws no
 * handles (the overlay does) and reports taps and long-presses in screen
 * space. The test tag sits on the wrapping [Box]: MapLibre's `AndroidView`
 * swallows semantics.
 */
@Composable
fun PlannerMapView(
    state: PlannerState,
    projection: MapLibreProjection,
    onTap: (ScreenPoint) -> Unit,
    onLongPress: (ScreenPoint) -> Unit,
    onFitHandled: () -> Unit,
    bottomInsetPx: Int,
    modifier: Modifier = Modifier,
) {
    val context = LocalContext.current
    val lifecycle = LocalLifecycleOwner.current.lifecycle
    val density = LocalDensity.current.density
    val accent = remember { accentColor() }
    val mapView = remember { MapLibre.getInstance(context); MapView(context) }
    var routeSource by remember { mutableStateOf<GeoJsonSource?>(null) }
    var bandSource by remember { mutableStateOf<GeoJsonSource?>(null) }
    var styleUrl by remember { mutableStateOf(mapStyleUrl()) }

    // On a fresh install the remote path configuration (and so the style URL) lands a moment after launch.
    LaunchedEffect(Unit) {
        var waited = 0
        while (styleUrl == null && waited < 10_000) {
            delay(300)
            waited += 300
            styleUrl = mapStyleUrl()
        }
    }

    DisposableEffect(lifecycle) {
        mapView.onCreate(null)
        val observer = LifecycleEventObserver { _, event ->
            when (event) {
                Lifecycle.Event.ON_START -> mapView.onStart()
                Lifecycle.Event.ON_RESUME -> mapView.onResume()
                Lifecycle.Event.ON_PAUSE -> mapView.onPause()
                Lifecycle.Event.ON_STOP -> mapView.onStop()
                else -> Unit
            }
        }
        lifecycle.addObserver(observer)
        onDispose {
            lifecycle.removeObserver(observer)
            projection.ready = false
            projection.map = null
            mapView.onDestroy()
        }
    }

    // The wrapper carries the tag; the AndroidView inside stays untagged.
    Box(modifier.testTag("planner-map")) {
        AndroidView(factory = {
            mapView.getMapAsync { map ->
                projection.map = map
                map.uiSettings.isTiltGesturesEnabled = false
                map.moveCamera(CameraUpdateFactory.newLatLngZoom(PARIS, 12.0))
                map.addOnCameraMoveListener { projection.tick++ }
                map.addOnCameraIdleListener { projection.tick++ }
                map.addOnMapLongClickListener { ll ->
                    onLongPress(map.projection.toScreenLocation(ll).let { ScreenPoint(it.x, it.y) })
                    true
                }
                map.addOnMapClickListener { ll ->
                    onTap(map.projection.toScreenLocation(ll).let { ScreenPoint(it.x, it.y) })
                    true
                }
            }
            mapView
        }, modifier = Modifier.fillMaxSize())
    }

    // Applied once the style URL is known and the map is ready.
    LaunchedEffect(styleUrl, projection.map) {
        val map = projection.map ?: return@LaunchedEffect
        val url = styleUrl ?: return@LaunchedEffect
        map.setStyle(Style.Builder().fromUri(url)) { style ->
            val route = GeoJsonSource(ROUTE_SOURCE).also(style::addSource)
            style.addLayer(
                LineLayer("planner-route-casing", ROUTE_SOURCE).withProperties(
                    PropertyFactory.lineColor(Color.WHITE), PropertyFactory.lineWidth(9f), PropertyFactory.lineOpacity(0.9f),
                    PropertyFactory.lineCap(Property.LINE_CAP_ROUND), PropertyFactory.lineJoin(Property.LINE_JOIN_ROUND),
                ),
            )
            style.addLayer(
                LineLayer("planner-route-line", ROUTE_SOURCE).withProperties(
                    PropertyFactory.lineColor(accent), PropertyFactory.lineWidth(5f),
                    PropertyFactory.lineCap(Property.LINE_CAP_ROUND), PropertyFactory.lineJoin(Property.LINE_JOIN_ROUND),
                ),
            )
            val band = GeoJsonSource(BAND_SOURCE).also(style::addSource)
            style.addLayer(
                LineLayer("planner-band-line", BAND_SOURCE).withProperties(
                    PropertyFactory.lineColor(accent), PropertyFactory.lineWidth(3f),
                    PropertyFactory.lineDasharray(arrayOf(2f, 1.5f)),
                ),
            )
            routeSource = route
            bandSource = band
            projection.ready = true
        }
    }

    LaunchedEffect(routeSource, state.route) {
        routeSource?.setGeoJson(lineOrEmpty(state.route))
        if (state.pendingFit && state.route.size >= 2) {
            val bounds = LatLngBounds.Builder().includes(state.route.map { LatLng(it.lat, it.lng) }).build()
            val top = (120 * density).toInt()
            projection.map?.animateCamera(CameraUpdateFactory.newLatLngBounds(bounds, 60, top, 60, bottomInsetPx.coerceAtLeast(60)))
            onFitHandled()
        }
    }
    LaunchedEffect(bandSource, state.rubberBand) {
        bandSource?.setGeoJson(lineOrEmpty(state.rubberBand))
    }
}

private fun lineOrEmpty(coords: List<Coord>): FeatureCollection =
    if (coords.size >= 2) {
        FeatureCollection.fromFeature(Feature.fromGeometry(LineString.fromLngLats(coords.map { Point.fromLngLat(it.lng, it.lat) })))
    } else {
        FeatureCollection.fromFeatures(emptyList())
    }

private fun mapStyleUrl(): String? = Hotwire.config.pathConfiguration.settings["map_style_url"] as? String

private fun accentColor(): Int {
    val hex = Hotwire.config.pathConfiguration.settings["map_accent"] as? String ?: FALLBACK_ACCENT
    return runCatching { Color.parseColor(hex) }.getOrDefault(Color.parseColor(FALLBACK_ACCENT))
}
