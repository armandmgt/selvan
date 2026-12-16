package fr.armandmgt.selvan.features.activities

import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import okhttp3.HttpUrl.Companion.toHttpUrl
import okhttp3.OkHttpClient
import okhttp3.Request
import java.io.IOException

/** One list row, as `GET /activities.json` serves it (SI units, see docs/native-json-api.md). */
@Serializable
data class ActivitySummary(
    val id: Long,
    val name: String,
    val sport: String,
    @SerialName("start_time") val startTime: String,
    val location: String? = null,
    /** Metres. */
    val distance: Double? = null,
    /** Seconds. */
    @SerialName("moving_time") val movingTime: Long = 0,
    /** Metres. */
    @SerialName("total_elevation_gain") val totalElevationGain: Double? = null,
)

@Serializable
data class ActivitiesPage(
    val activities: List<ActivitySummary>,
    /** Opaque keyset cursor for the following page; null on the last one. */
    @SerialName("next_page") val nextPage: String? = null,
)

/** The list endpoint. A fake in the screen model's tests, [OkHttpActivitiesApi] in the app. */
interface ActivitiesApi {
    /** The first page when [cursor] is null, else the page the cursor points at. */
    suspend fun page(cursor: String?): ActivitiesPage
}

class ApiException(val status: Int) : IOException("HTTP $status")

class OkHttpActivitiesApi(
    private val client: OkHttpClient,
    baseUrl: String,
) : ActivitiesApi {
    private val endpoint = baseUrl.trimEnd('/').plus("/activities.json").toHttpUrl()

    override suspend fun page(cursor: String?): ActivitiesPage = withContext(Dispatchers.IO) {
        val url = endpoint.newBuilder().apply { if (cursor != null) addQueryParameter("page", cursor) }.build()
        client.newCall(Request.Builder().url(url).header("Accept", "application/json").build()).execute().use { response ->
            if (!response.isSuccessful) throw ApiException(response.code)
            decode(response.body.string())
        }
    }

    companion object {
        private val json = Json { ignoreUnknownKeys = true }

        fun decode(body: String): ActivitiesPage = json.decodeFromString(ActivitiesPage.serializer(), body)
    }
}
