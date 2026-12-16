package fr.armandmgt.selvan.features.dashboard

import fr.armandmgt.selvan.features.activities.ActivityFormat
import java.time.LocalDate
import java.time.ZoneId
import java.util.Locale
import kotlin.math.roundToInt
import kotlin.math.roundToLong

enum class BarState { Empty, Active, Current }

/** [height] is a 0..1 fraction of the chart's height. */
data class Bar(val height: Float, val state: BarState)

/** Every label the hero, strip and chart show, built from a [Period]'s `key` and `start`s. */
data class PeriodLabels(
    val hero: String,
    val activeUnit: String,
    /** "/ 12" after the active count; null on "Tout". */
    val totalBuckets: Int?,
    val chart: String,
    val rangeStart: String,
    val rangeEnd: String,
)

/** The dashboard's formatting rules, kept pure so they live in JVM tests. */
object DashboardFormat {
    /** A bar never drops below this share of the chart, so an empty bucket stays visible. */
    const val MIN_BAR = 0.06f

    /**
     * Heights normalised to the tallest bucket, with a [MIN_BAR] stub. The last
     * bucket is the current one and is highlighted; an empty bucket (even the
     * last) is a neutral stub.
     */
    fun bars(buckets: List<Bucket>): List<Bar> {
        val max = buckets.maxOfOrNull { it.distance }?.takeIf { it > 0 } ?: 1.0
        val last = buckets.lastIndex
        return buckets.mapIndexed { i, bucket ->
            when {
                bucket.distance <= 0 -> Bar(MIN_BAR, BarState.Empty)
                else -> Bar(
                    (bucket.distance / max).toFloat().coerceAtLeast(MIN_BAR),
                    if (i == last) BarState.Current else BarState.Active,
                )
            }
        }
    }

    fun labels(period: Period): PeriodLabels {
        val n = period.buckets.size
        val firstYear = period.buckets.firstOrNull()?.let { year(it.start) }
        val lastYear = period.buckets.lastOrNull()?.let { year(it.start) }
        return when (period.key) {
            "week" -> PeriodLabels("Distance · cette semaine", "semaines actives", n, "$n dernières semaines", "il y a $n sem.", "cette sem.")
            "month" -> PeriodLabels("Distance · ce mois-ci", "mois actifs", n, "$n derniers mois", "il y a $n mois", "ce mois")
            "year" -> PeriodLabels("Distance · cette année", "années actives", n, "$n dernières années", firstYear.orEmpty(), lastYear.orEmpty())
            else -> PeriodLabels("Distance · depuis le début", "sorties au total", null, "par année", firstYear.orEmpty(), lastYear.orEmpty())
        }
    }

    private fun year(isoDate: String): String = LocalDate.parse(isoDate).year.toString()

    /** `12 345`: a plain space between thousands, as the web renders them. */
    fun grouped(value: Long): String {
        val digits = Math.abs(value).toString()
        val spaced = digits.reversed().chunked(3).joinToString(" ").reversed()
        return if (value < 0) "-$spaced" else spaced
    }

    fun kilometers(meters: Double): String = grouped((meters / 1000.0).roundToLong())

    fun elevation(meters: Double): String = grouped(meters.roundToLong())

    /** `0h`, `2h00`, `5h07`, then whole hours (`30 h`) from a day up. */
    fun hours(seconds: Long): String {
        if (seconds <= 0) return "0h"
        val h = seconds / 3600
        val m = (seconds % 3600) / 60
        return if (h < 24) "${h}h${m.toString().padStart(2, '0')}" else "$h h"
    }

    fun deltaLabel(deltaPct: Int): String = "${Math.abs(deltaPct)}%"

    fun sorties(count: Int) = if (count == 1) "Sortie" else "Sorties"

    fun recordDistance(meters: Double) = "${(meters / 1000.0).roundToInt()} km"

    fun recordElevation(meters: Double) = "${meters.toInt()} m"

    fun recordSpeed(metersPerSecond: Double) = String.format(Locale.FRANCE, "%.1f km/h", metersPerSecond * 3.6)

    /** `10 janv. 2026 · 42 km`: dated like the Activités list. */
    fun awaitingNameHeader(row: AwaitingName, zone: ZoneId = ZoneId.systemDefault()): String =
        listOfNotNull(ActivityFormat.date(row.startTime, zone).takeIf { it.isNotEmpty() }, rowDistance(row.distance))
            .joinToString(" · ")

    /** `12,3 km · 1h05 · 340 m D+`: a row's figures. */
    fun rowDistance(meters: Double?) = meters?.let { "${(it / 1000.0).roundToInt()} km" }

    fun rowElevation(meters: Double?) = meters?.let { "${it.toInt()} m D+" }
}
