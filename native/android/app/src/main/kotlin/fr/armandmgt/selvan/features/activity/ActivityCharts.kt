package fr.armandmgt.selvan.features.activity

enum class ChartMetric(val label: String, val unit: String) {
    Speed("Vitesse", "km/h"),
    Cadence("Cadence", "rpm"),
    Power("Puissance", "W"),
    HeartRate("FC", "bpm"),
}

/**
 * One metric over the activity. [indices] are positions in the streams (the x
 * values of the chart), so a scrub on the chart IS a stream index, the same
 * unit the elevation profile and the selection model speak.
 */
data class MetricSeries(
    val metric: ChartMetric,
    val indices: List<Int>,
    /** Display units: km/h for speed, the raw value otherwise. */
    val values: List<Double>,
) {
    val label get() = metric.label

    companion object {
        fun build(
            metric: ChartMetric,
            raw: List<Double?>,
            convert: (Double) -> Double = { it },
        ): MetricSeries? {
            val indices = ArrayList<Int>()
            val values = ArrayList<Double>()
            raw.forEachIndexed { i, v ->
                if (v != null) {
                    indices += i
                    values += convert(v)
                }
            }
            return if (values.size >= 2) MetricSeries(metric, indices, values) else null
        }
    }
}

/** The chart's picker options: only series that have data. */
data class MetricCharts(val series: List<MetricSeries>, val elapsedS: List<Int?>) {
    /** `1 h 23` / `45 min 05` for the sample at stream [index]. */
    fun elapsedLabel(index: Int): String =
        elapsedS.getOrNull(index)?.let { ActivityFormat.duration(it) } ?: ""

    companion object {
        /** Null when the activity has no metric series at all. */
        fun from(streams: ActivityStreams): MetricCharts? {
            val series = listOfNotNull(
                MetricSeries.build(ChartMetric.Speed, streams.speed) { it * 3.6 },
                MetricSeries.build(ChartMetric.Cadence, streams.cadence),
                MetricSeries.build(ChartMetric.Power, streams.power),
                MetricSeries.build(ChartMetric.HeartRate, streams.heartRate),
            )
            return series.takeIf { it.isNotEmpty() }?.let { MetricCharts(it, streams.elapsedS) }
        }
    }
}
