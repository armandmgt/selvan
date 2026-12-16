package fr.armandmgt.selvan.features.activity

import android.graphics.Color
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.viewinterop.AndroidView
import fr.armandmgt.selvan.features.record.AndroidMapConfig
import fr.armandmgt.selvan.features.record.rememberRecordingMapView
import kotlinx.coroutines.delay
import org.maplibre.android.camera.CameraUpdateFactory
import org.maplibre.android.geometry.LatLngBounds
import org.maplibre.android.maps.MapLibreMap
import org.maplibre.android.maps.Style
import org.maplibre.android.style.layers.CircleLayer
import org.maplibre.android.style.layers.LineLayer
import org.maplibre.android.style.layers.Property
import org.maplibre.android.style.layers.PropertyFactory
import org.maplibre.android.style.sources.GeoJsonSource
import org.maplibre.geojson.Feature
import org.maplibre.geojson.FeatureCollection
import org.maplibre.geojson.Point

private const val TRACK_SOURCE = "activity-track"
private const val HIGHLIGHT_SOURCE = "activity-highlight"
private const val SCRUB_SOURCE = "activity-scrub"
private const val FIT_PADDING_PX = 48

/**
 * The thin MapLibre view behind [ActivityMapModel]: it draws the model and holds
 * no activity logic of its own. Real pixels only exist on a device or emulator,
 * where the layers' rendered-feature counts are the assertion (see the README).
 */
@Composable
fun MapLibreActivityMap(model: ActivityMapModel, modifier: Modifier = Modifier) {
    val mapView = rememberRecordingMapView()
    val accent = remember { AndroidMapConfig.accentColor() }
    var styleUrl by remember { mutableStateOf(AndroidMapConfig.styleUrl()) }
    val holder = remember { Holder() }

    // On a fresh install the remote path configuration (with the style URL) can
    // land a moment after the bundled one.
    LaunchedEffect(Unit) {
        var waited = 0
        while (styleUrl == null && waited < 10_000) {
            delay(300)
            waited += 300
            styleUrl = AndroidMapConfig.styleUrl()
        }
    }

    AndroidView(factory = { mapView }, modifier = modifier) { view ->
        if (!holder.requested) {
            holder.requested = true
            view.getMapAsync { map ->
                holder.map = map
                map.uiSettings.isTiltGesturesEnabled = false
                holder.install(styleUrl, accent, model)
            }
        }
    }
    LaunchedEffect(styleUrl) { holder.install(styleUrl, accent, model) }
    LaunchedEffect(model) { holder.render(model) }
}

private class Holder {
    var requested = false
    var map: MapLibreMap? = null
    private var styled = false
    private var track: GeoJsonSource? = null
    private var highlight: GeoJsonSource? = null
    private var scrub: GeoJsonSource? = null

    fun install(styleUrl: String?, accent: Int, model: ActivityMapModel) {
        val map = map ?: return
        if (styled || styleUrl == null) return
        styled = true
        map.setStyle(Style.Builder().fromUri(styleUrl)) { style ->
            track = GeoJsonSource(TRACK_SOURCE).also(style::addSource)
            highlight = GeoJsonSource(HIGHLIGHT_SOURCE).also(style::addSource)
            scrub = GeoJsonSource(SCRUB_SOURCE).also(style::addSource)
            style.addLayer(line("activity-track-casing", TRACK_SOURCE, Color.WHITE, 8f))
            style.addLayer(line("activity-track-line", TRACK_SOURCE, accent, 5f))
            style.addLayer(line("activity-highlight-line", HIGHLIGHT_SOURCE, Color.parseColor("#1d4ed8"), 6f))
            style.addLayer(
                CircleLayer("activity-scrub-dot", SCRUB_SOURCE).withProperties(
                    PropertyFactory.circleColor(accent),
                    PropertyFactory.circleRadius(7f),
                    PropertyFactory.circleStrokeColor(Color.WHITE),
                    PropertyFactory.circleStrokeWidth(3f),
                ),
            )
            render(model, fit = true)
        }
    }

    fun render(model: ActivityMapModel, fit: Boolean = false) {
        val map = map ?: return
        track?.setGeoJson(model.trackGeoJson)
        highlight?.setGeoJson(model.highlightGeoJson ?: EMPTY)
        scrub?.setGeoJson(
            model.scrubPoint?.let { Feature.fromGeometry(Point.fromLngLat(it.lng, it.lat)).toJson() } ?: EMPTY,
        )
        if (fit && track != null) {
            val b = model.bounds
            val box = LatLngBounds.from(b.north, b.east, b.south, b.west)
            map.moveCamera(CameraUpdateFactory.newLatLngBounds(box, FIT_PADDING_PX))
        }
    }

    private fun line(id: String, source: String, color: Int, width: Float) =
        LineLayer(id, source).withProperties(
            PropertyFactory.lineColor(color),
            PropertyFactory.lineWidth(width),
            PropertyFactory.lineCap(Property.LINE_CAP_ROUND),
            PropertyFactory.lineJoin(Property.LINE_JOIN_ROUND),
        )

    private companion object {
        val EMPTY: String = FeatureCollection.fromFeatures(emptyList()).toJson()
    }
}
