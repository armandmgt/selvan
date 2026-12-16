package fr.armandmgt.selvan.features.activity

/** What the user is pointing at: a chart sample (scrub) and/or a time range (effort, chart range). */
data class SelectionState(
    /** Index into the streams, or null when nothing is scrubbed. */
    val scrubIndex: Int? = null,
    /** Elapsed seconds, inclusive. */
    val rangeS: IntRange? = null,
)

/**
 * The selection model: turns a chart index or a range into what the map shows.
 * Scrubbing the elevation profile or the metric chart moves the marker
 * (index -> coordinate); selecting a range highlights its sub-line
 * (range -> highlight). Pure data, no Compose and no MapLibre.
 */
class ActivitySelection(
    private val elapsedS: List<Int?>,
    private val coordinate: List<List<Double>?>,
) {
    /** Where the marker goes for stream [index]; null for no index or a sample without a GPS fix. */
    fun markerAt(index: Int?): LngLat? {
        val c = index?.let { coordinate.getOrNull(it) } ?: return null
        return if (c.size >= 2) LngLat(c[0], c[1]) else null
    }

    /** The elapsed-seconds range between two stream indices (either order); null if either has no time. */
    fun rangeBetween(startIndex: Int, endIndex: Int): IntRange? {
        val a = elapsedS.getOrNull(startIndex) ?: return null
        val b = elapsedS.getOrNull(endIndex) ?: return null
        return minOf(a, b)..maxOf(a, b)
    }

    /** [map] with the marker and the highlight of [state] applied. */
    fun applyTo(map: ActivityMapModel, state: SelectionState): ActivityMapModel =
        map.scrubbedToPoint(markerAt(state.scrubIndex))
            .highlighting(state.rangeS?.first, state.rangeS?.last)

    companion object {
        val EMPTY = ActivitySelection(emptyList(), emptyList())

        fun from(streams: ActivityStreams) = ActivitySelection(streams.elapsedS, streams.coordinate)
    }
}
