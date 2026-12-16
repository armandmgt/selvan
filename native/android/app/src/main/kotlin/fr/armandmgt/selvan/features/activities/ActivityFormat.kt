package fr.armandmgt.selvan.features.activities

import java.time.OffsetDateTime
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.util.Locale

/** Display formatting for list rows: the API carries SI units, the app writes the labels. */
object ActivityFormat {
    private val dateFormat = DateTimeFormatter.ofPattern("d MMM yyyy", Locale.FRENCH)

    /** `42,5 km` from metres; null when the activity has no distance. */
    fun distance(meters: Double?): String? =
        meters?.let { String.format(Locale.FRANCE, "%.1f km", it / 1000) }

    /** `1 h 50` from an hour up, else `45 min`. */
    fun duration(seconds: Long): String {
        val minutes = seconds.coerceAtLeast(0) / 60
        return if (minutes >= 60) "%d h %02d".format(minutes / 60, minutes % 60) else "$minutes min"
    }

    /** `320 m` of climbing; null when unknown or flat. */
    fun elevation(meters: Double?): String? =
        meters?.takeIf { it >= 1 }?.let { "%d m".format(Math.round(it)) }

    /** `10 janv. 2026`: the timestamp's day in [zone], whatever offset it was sent in; empty when unreadable. */
    fun date(iso8601: String, zone: ZoneId = ZoneId.systemDefault()): String =
        runCatching { OffsetDateTime.parse(iso8601).atZoneSameInstant(zone).format(dateFormat) }.getOrDefault("")

    /** `Paris · 10 janv. 2026`, or just the date without a location. */
    fun subtitle(activity: ActivitySummary, zone: ZoneId = ZoneId.systemDefault()): String =
        listOfNotNull(activity.location?.takeIf { it.isNotBlank() }, date(activity.startTime, zone).takeIf { it.isNotEmpty() })
            .joinToString(" · ")
}
