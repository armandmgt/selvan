package fr.armandmgt.selvan.features.activity

data class MetricModel(val label: String, val value: String)

data class GearLine(val id: Long, val name: String, val kind: String?) {
    /** The Hotwire gear page the line pushes. */
    fun path() = "/gears/$id"
}

/** Altitude over distance, ready to draw. Only the samples that have an altitude. */
data class ElevationProfile(
    /** Metres from the start. */
    val distances: List<Double>,
    val altitudes: List<Double>,
    /** Index of each sample in the streams, so a scrub maps back to the shared selection. */
    val indices: List<Int> = distances.indices.toList(),
) {
    /** The stream index of the sample closest to [fraction] (0..1) of the distance. */
    fun indexAt(fraction: Float): Int {
        val target = fraction.coerceIn(0f, 1f) * totalDistance
        val nearest = distances.indices.minBy { kotlin.math.abs(distances[it] - target) }
        return indices[nearest]
    }

    val minAltitude get() = altitudes.min()
    val maxAltitude get() = altitudes.max()
    val totalDistance get() = distances.max()
}

/**
 * Everything the detail screen renders, already formatted. Built from the two
 * JSON documents, so the show/hide rules live here and are testable without a
 * screen: no map without GPS, no chart without data, no metric without a value.
 */
data class ActivityDetailModel(
    val id: Long,
    val sport: String,
    val title: String,
    /** `samedi 10 janvier 2026 · Paris` */
    val subtitle: String,
    val gear: GearLine?,
    val description: String?,
    val metrics: List<MetricModel>,
    val elevation: ElevationProfile?,
    val map: ActivityMapModel?,
    /** The metric chart's series; null when no series has data. */
    val charts: MetricCharts? = null,
    /** Chart index / effort range -> marker / highlight on [map]. */
    val selection: ActivitySelection = ActivitySelection.EMPTY,
    val effort: EffortScoreModel? = null,
    val zones: ZonesModel = ZonesModel(),
    val visibility: Visibility = Visibility.Private,
    /** The signed share link; null unless the activity is shareable or public. */
    val shareUrl: String? = null,
    val efforts: EffortsModel = EffortsModel(),
) {
    /** The nav bar's share button: only when there is a link to share. */
    val canShare: Boolean get() = shareUrl != null && visibility != Visibility.Private

    /** [visibility] and [shareUrl] as the visibility `PATCH` answered them. */
    fun withVisibility(visibility: Visibility, shareUrl: String?) = copy(visibility = visibility, shareUrl = shareUrl)

    companion object {
        fun from(document: ActivityDocument, streams: ActivityStreams): ActivityDetailModel {
            val running = document.sportCategory == "running"
            return ActivityDetailModel(
                id = document.id,
                sport = document.sport,
                title = document.name?.takeIf { it.isNotBlank() } ?: "Activité",
                subtitle = listOfNotNull(
                    ActivityFormat.date(document.startTime),
                    document.location?.takeIf { it.isNotBlank() },
                ).joinToString(" · "),
                gear = document.gear?.let { GearLine(it.id, it.name, it.kind) },
                description = document.description?.takeIf { it.isNotBlank() },
                metrics = metrics(document, running),
                elevation = elevation(streams),
                map = ActivityMapModel.from(document, streams),
                charts = MetricCharts.from(streams),
                selection = ActivitySelection.from(streams),
                effort = EffortScoreModel.from(document.effortScore),
                zones = ZonesModel.from(document),
                visibility = Visibility.fromWire(document.visibility),
                shareUrl = document.shareUrl,
                efforts = EffortsModel.from(document, hasTrack = document.track != null),
            )
        }

        private fun metrics(a: ActivityDocument, running: Boolean): List<MetricModel> = buildList {
            a.distance?.let { add(MetricModel("Distance", ActivityFormat.distance(it))) }
            a.movingTime?.let { add(MetricModel("Durée de déplacement", ActivityFormat.duration(it))) }
            a.totalElevationGain?.let { add(MetricModel("Dénivelé positif", ActivityFormat.elevation(it))) }
            if (running) {
                a.avgSpeed?.let { speed -> ActivityFormat.pace(speed)?.let { add(MetricModel("Allure moyenne", it)) } }
            } else {
                a.avgSpeed?.let { add(MetricModel("Vitesse moyenne", ActivityFormat.speed(it))) }
            }
            a.maxSpeed?.let { add(MetricModel("Vitesse max", ActivityFormat.speed(it))) }
            a.avgHeartRate?.let { add(MetricModel("FC moyenne", ActivityFormat.heartRate(it))) }
            a.maxHeartRate?.let { add(MetricModel("FC max", ActivityFormat.heartRate(it))) }
            a.avgPower?.let { add(MetricModel("Puissance moyenne", ActivityFormat.power(it))) }
            a.normalizedPower?.let { add(MetricModel("Puissance pondérée", ActivityFormat.power(it))) }
            a.maxPower?.let { add(MetricModel("Puissance max", ActivityFormat.power(it))) }
            a.avgCadence?.let { add(MetricModel("Cadence moyenne", ActivityFormat.cadence(it, running))) }
        }

        private fun elevation(streams: ActivityStreams): ElevationProfile? {
            val distances = ArrayList<Double>()
            val altitudes = ArrayList<Double>()
            val indices = ArrayList<Int>()
            streams.altitude.forEachIndexed { i, altitude ->
                val distance = streams.distance.getOrNull(i)
                if (altitude != null && distance != null) {
                    distances += distance
                    altitudes += altitude
                    indices += i
                }
            }
            return if (altitudes.size >= 2) ElevationProfile(distances, altitudes, indices) else null
        }
    }
}
