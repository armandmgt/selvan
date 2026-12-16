package fr.armandmgt.selvan.features.activity

import kotlin.math.roundToInt

/** Who the activity is visible to. [wire] is the Rails enum key the API reads and writes. */
enum class Visibility(val wire: String, val label: String, val hint: String) {
    Private("private", "Privée", "Vous seul·e"),
    Shareable("shareable", "Partageable", "Quiconque a le lien"),
    Public("public", "Publique", "Visible par vos amis");

    companion object {
        fun fromWire(wire: String): Visibility = entries.firstOrNull { it.wire == wire } ?: Private
    }
}

/** One best effort or segment effort row, already formatted. */
data class EffortRow(
    val id: Long,
    val kind: Kind,
    val title: String,
    /** Time, or watts for a power effort. */
    val value: String,
    /** Pace or speed; null for power efforts and segments. */
    val rate: String?,
    /** `PR`, `2e`, `3e`; never on a removed effort. */
    val badge: String?,
    val removed: Boolean,
    /** A segment effort outside the leaderboard. */
    val isPrivate: Boolean,
    /** Elapsed seconds, to highlight on the map; null when the effort has no GPS range. */
    val range: IntRange?,
    val segmentId: Long? = null,
) {
    enum class Kind { Best, Segment }

    /** Selection key: ids overlap between the two tables. */
    val key: String get() = "${kind.name}-$id"
}

/** The "Meilleurs efforts" and "Segments" sections. */
data class EffortsModel(
    val best: List<EffortRow> = emptyList(),
    val segments: List<EffortRow> = emptyList(),
    /** "Créer un segment" is offered on cycling and running activities that have a GPS track. */
    val canCreateSegment: Boolean = false,
) {
    companion object {
        fun from(document: ActivityDocument, hasTrack: Boolean): EffortsModel {
            val running = document.sportCategory == "running"
            return EffortsModel(
                best = document.bestEfforts.map { bestRow(it, running) },
                segments = document.segmentEfforts.map(::segmentRow),
                canCreateSegment = hasTrack && document.sportCategory in setOf("cycling", "running"),
            )
        }

        private fun bestRow(e: BestEffortJson, running: Boolean): EffortRow {
            val power = e.kind == "power"
            val label = LABELS[e.key] ?: e.key
            return EffortRow(
                id = e.id,
                kind = EffortRow.Kind.Best,
                title = if (power) "Puissance $label" else label,
                value = if (power) ActivityFormat.power(e.averagePower ?: 0.0) else time(e.elapsedSeconds),
                rate = if (power) null else rate(e, running),
                badge = if (e.removed) null else badge(e.rank),
                removed = e.removed,
                isPrivate = false,
                range = range(e.startS, e.endS),
            )
        }

        private fun segmentRow(e: SegmentEffortJson) = EffortRow(
            id = e.id,
            kind = EffortRow.Kind.Segment,
            title = e.name,
            value = time(e.elapsedSeconds),
            rate = null,
            badge = badge(e.rank),
            removed = false,
            isPrivate = e.isPrivate,
            range = range(e.startS, e.endS),
            segmentId = e.segmentId,
        )

        private fun range(start: Int?, end: Int?): IntRange? = if (start != null && end != null) start..end else null

        private fun badge(rank: Int?): String? = when (rank) {
            1 -> "PR"
            2 -> "2e"
            3 -> "3e"
            else -> null
        }

        private fun rate(e: BestEffortJson, running: Boolean): String? {
            val meters = e.meters?.takeIf { it > 0 && e.elapsedSeconds > 0 } ?: return null
            val speed = meters / e.elapsedSeconds
            return if (running) ActivityFormat.pace(speed) else ActivityFormat.speed(speed)
        }

        /** `1500` s -> `25:00`, `4980` s -> `1:23:00`, like the web's `best_effort_time`. */
        fun time(seconds: Double): String {
            val total = seconds.roundToInt()
            val h = total / 3600
            val m = total % 3600 / 60
            val s = total % 60
            return if (h > 0) "%d:%02d:%02d".format(h, m, s) else "%d:%02d".format(m, s)
        }

        /** `best_effort.distance.*` from config/locales/fr.yml. */
        private val LABELS = mapOf(
            "400m" to "400 m", "half_mile" to "½ mile", "1k" to "1 km", "1_mile" to "1 mile",
            "2_miles" to "2 miles", "5k" to "5 km", "10k" to "10 km", "15k" to "15 km",
            "10_miles" to "10 miles", "20k" to "20 km", "half_marathon" to "Semi-marathon",
            "30k" to "30 km", "marathon" to "Marathon", "40k" to "40 km", "50k" to "50 km",
            "50_miles" to "50 miles", "80k" to "80 km", "90k" to "90 km", "100k" to "100 km",
            "100_miles" to "100 miles", "180k" to "180 km",
            "power_5s" to "5 s", "power_30s" to "30 s", "power_1m" to "1 min", "power_5m" to "5 min",
            "power_10m" to "10 min", "power_20m" to "20 min", "power_30m" to "30 min",
            "power_1h" to "1 h", "power_2h" to "2 h",
        )
    }
}
