package fr.armandmgt.selvan.features.activity

import java.text.NumberFormat
import java.time.OffsetDateTime
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.util.Locale
import kotlin.math.floor
import kotlin.math.roundToInt

/**
 * Display formatting for SI values from the JSON API. The server never sends
 * km/h, paces or French dates; every one is made here (docs/native-json-api.md).
 */
object ActivityFormat {
    private val french = Locale.FRANCE
    private val dateFormatter = DateTimeFormatter.ofPattern("EEEE d MMMM yyyy", french)
    private const val NBSP = " " // narrow no-break space, French thousands separator and unit gap

    /** `5000.0` m -> `5 km`, `12340.0` -> `12,34 km`. */
    fun distance(meters: Double): String = "${decimal(meters / 1000.0, 2)} km"

    /** `4980` s -> `1 h 23`, `2705` s -> `45 min 05`, `42` s -> `42 s`. */
    fun duration(totalSeconds: Int): String {
        val h = totalSeconds / 3600
        val m = totalSeconds % 3600 / 60
        val s = totalSeconds % 60
        return when {
            h > 0 -> "$h h ${m.toString().padStart(2, '0')}"
            m > 0 -> "$m min ${s.toString().padStart(2, '0')}"
            else -> "$s s"
        }
    }

    fun elevation(meters: Double): String = "${meters.toInt()} m"

    /** Metres per second -> `41,7 km/h`. */
    fun speed(metersPerSecond: Double): String = "${decimal(metersPerSecond * 3.6, 1)} km/h"

    /** Metres per second -> `5:30 /km`, or null when stationary. */
    fun pace(metersPerSecond: Double): String? {
        if (metersPerSecond <= 0.0) return null
        val secondsPerKm = 1000.0 / metersPerSecond
        var minutes = floor(secondsPerKm / 60).toInt()
        var seconds = (secondsPerKm % 60).roundToInt()
        if (seconds == 60) {
            minutes += 1
            seconds = 0
        }
        return "$minutes:${seconds.toString().padStart(2, '0')} /km"
    }

    fun heartRate(bpm: Int): String = "$bpm bpm"

    fun power(watts: Number): String = "${watts.toDouble().roundToInt()} W"

    fun cadence(value: Int, running: Boolean): String = "$value ${if (running) "spm" else "rpm"}"

    /** An ISO 8601 timestamp in any offset -> `samedi 10 janvier 2026` in [zone]; null when unreadable. */
    fun date(iso: String, zone: ZoneId = ZoneId.systemDefault()): String? =
        runCatching { dateFormatter.format(OffsetDateTime.parse(iso).atZoneSameInstant(zone)) }.getOrNull()

    private fun decimal(value: Double, fractionDigits: Int): String =
        NumberFormat.getNumberInstance(french).apply {
            minimumFractionDigits = 0
            maximumFractionDigits = fractionDigits
            isGroupingUsed = false
        }.format(value)
}
