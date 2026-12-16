package fr.armandmgt.selvan.features.dashboard

import fr.armandmgt.selvan.features.activities.ActivitySummary
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json

/** `GET /.json` (ActivityFeedsController#index, docs/native-json-api.md). */
@Serializable
data class Dashboard(
    val periods: List<Period>,
    @SerialName("awaiting_name") val awaitingName: List<AwaitingName> = emptyList(),
    @SerialName("overdue_components") val overdueComponents: List<OverdueComponent> = emptyList(),
    val records: Records = Records(),
    val recent: List<ActivitySummary> = emptyList(),
) {
    fun period(key: PeriodKey): Period? = periods.firstOrNull { it.key == key.wire }

    /** A user with no activities sees zeroed periods and the empty-state line. */
    val isEmpty: Boolean get() = recent.isEmpty()
}

@Serializable
data class Period(
    val key: String,
    val distance: Double,
    @SerialName("moving_time") val movingTime: Long,
    @SerialName("elevation_gain") val elevationGain: Double,
    val count: Int,
    val buckets: List<Bucket>,
    @SerialName("delta_pct") val deltaPct: Int? = null,
    @SerialName("active_count") val activeCount: Int,
)

/** [start] is an ISO date (`2026-01-12`); the label is the app's to build. */
@Serializable
data class Bucket(val start: String, val distance: Double)

@Serializable
data class AwaitingName(
    val id: Long,
    val sport: String,
    @SerialName("start_time") val startTime: String,
    val distance: Double? = null,
)

@Serializable
data class OverdueComponent(
    val id: Long,
    val kind: String,
    val nickname: String? = null,
    @SerialName("gear_id") val gearId: Long,
    @SerialName("gear_name") val gearName: String,
    val progress: Double,
    @SerialName("service_interval_km") val serviceIntervalKm: Int,
) {
    /** The Hotwire page the row pushes. */
    fun gearPath() = "/gears/$gearId"
}

/** `null` for a category the user never trained in. */
@Serializable
data class Records(val cycling: RecordSet? = null, val running: RecordSet? = null)

@Serializable
data class RecordSet(
    @SerialName("longest_distance") val longestDistance: Record? = null,
    @SerialName("most_elevation") val mostElevation: Record? = null,
    @SerialName("fastest_speed") val fastestSpeed: Record? = null,
)

@Serializable
data class Record(
    @SerialName("activity_id") val activityId: Long,
    @SerialName("activity_name") val activityName: String,
    val value: Double,
) {
    fun activityPath() = "/activities/$activityId"
}

/** `GET /notifications.json`: what the Tableau de bord tab's badge counts. */
@Serializable
data class NotificationCounts(
    @SerialName("awaiting_name") val awaitingName: Int = 0,
    @SerialName("components_overdue") val componentsOverdue: Int = 0,
) {
    val total: Int get() = awaitingName + componentsOverdue
}

enum class PeriodKey(val wire: String, val tab: String) {
    Week("week", "Semaine"),
    Month("month", "Mois"),
    Year("year", "Année"),
    All("all", "Tout"),
}

/** The error envelope (`render_json_error`). */
@Serializable
data class ApiErrorEnvelope(val error: ApiErrorBody)

@Serializable
data class ApiErrorBody(
    val code: String,
    val message: String = "",
    val fields: Map<String, List<String>>? = null,
)

internal val ApiJson = Json { ignoreUnknownKeys = true }
