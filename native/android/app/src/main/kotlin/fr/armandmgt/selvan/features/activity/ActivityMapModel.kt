package fr.armandmgt.selvan.features.activity

import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put

data class LngLat(val lng: Double, val lat: Double)

data class MapBounds(val west: Double, val south: Double, val east: Double, val north: Double)

/**
 * What the map shows, as plain data: the screen builds it, the thin map view
 * ([MapLibreActivityMap]) only renders it. Tests and snapshots swap the view for
 * a placeholder, so nothing here may touch MapLibre.
 *
 * - [trackGeoJson]: the route, a GeoJSON Feature (LineString).
 * - [bounds]: the camera box that fits the whole route.
 * - [scrubPoint]: the marker under the finger on a chart (next section).
 * - [highlightedRange] / [highlightGeoJson]: an effort or chart selection drawn
 *   over the route, as elapsed seconds and as the matching sub-line.
 */
data class ActivityMapModel(
    val trackGeoJson: String,
    val bounds: MapBounds,
    val scrubPoint: LngLat? = null,
    val highlightedRange: IntRange? = null,
    val highlightGeoJson: String? = null,
    private val timeline: List<TimedPoint> = emptyList(),
) {
    /** One located sample: elapsed seconds and where. */
    data class TimedPoint(val elapsedS: Int, val point: LngLat)

    /** Marker at the sample closest to [elapsedS], or none when [elapsedS] is null. */
    fun scrubbedTo(elapsedS: Int?): ActivityMapModel =
        copy(scrubPoint = elapsedS?.let { target -> timeline.minByOrNull { kotlin.math.abs(it.elapsedS - target) }?.point })

    /** Marker at exactly [point] (a chart index with no GPS fix has none), or none when null. */
    fun scrubbedToPoint(point: LngLat?): ActivityMapModel = copy(scrubPoint = point)

    /** Draws the part of the route between [startS] and [endS] (inclusive); null clears it. */
    fun highlighting(startS: Int?, endS: Int?): ActivityMapModel {
        if (startS == null || endS == null) return copy(highlightedRange = null, highlightGeoJson = null)
        val points = timeline.filter { it.elapsedS in startS..endS }.map { it.point }
        return copy(
            highlightedRange = startS..endS,
            highlightGeoJson = if (points.size >= 2) lineFeature(points).toString() else null,
        )
    }

    companion object {
        /** No map without a track: null when there is none (or fewer than two points), like the web. */
        fun from(document: ActivityDocument, streams: ActivityStreams): ActivityMapModel? {
            val points = document.track?.coordinates.orEmpty().mapNotNull { it.toLngLat() }
            if (points.size < 2) return null
            val timeline = streams.elapsedS.indices.mapNotNull { i ->
                val elapsed = streams.elapsedS[i] ?: return@mapNotNull null
                val point = streams.coordinate.getOrNull(i)?.toLngLat() ?: return@mapNotNull null
                TimedPoint(elapsed, point)
            }
            return ActivityMapModel(
                trackGeoJson = lineFeature(points).toString(),
                bounds = MapBounds(
                    west = points.minOf { it.lng },
                    south = points.minOf { it.lat },
                    east = points.maxOf { it.lng },
                    north = points.maxOf { it.lat },
                ),
                timeline = timeline,
            )
        }

        fun lineFeature(points: List<LngLat>): JsonObject = buildJsonObject {
            put("type", "Feature")
            put("properties", JsonObject(emptyMap()))
            put(
                "geometry",
                buildJsonObject {
                    put("type", "LineString")
                    put(
                        "coordinates",
                        JsonArray(points.map { JsonArray(listOf(JsonPrimitive(it.lng), JsonPrimitive(it.lat))) }),
                    )
                },
            )
        }

        private fun List<Double>.toLngLat(): LngLat? = if (size >= 2) LngLat(this[0], this[1]) else null
    }
}
