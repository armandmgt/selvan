package app.selvan.features.dashboard

import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.serialization.Serializable
import kotlinx.serialization.SerializationException
import kotlinx.serialization.decodeFromString
import okhttp3.FormBody
import okhttp3.HttpUrl.Companion.toHttpUrl
import okhttp3.OkHttpClient
import okhttp3.Request
import java.io.IOException

/** A failed call: the server's envelope, or a transport / decoding problem. */
data class ApiFailure(
    val status: Int,
    val code: String,
    val message: String,
    val fields: Map<String, List<String>> = emptyMap(),
) {
    companion object {
        fun network() = ApiFailure(0, "network", "Impossible de joindre le serveur.")
    }
}

sealed interface ApiResult<out T> {
    data class Ok<T>(val value: T) : ApiResult<T>
    data class Failed(val failure: ApiFailure) : ApiResult<Nothing>
}

/** The reads and the one write the Tableau de bord makes. */
interface DashboardApi {
    suspend fun dashboard(): ApiResult<Dashboard>
    suspend fun notifications(): ApiResult<NotificationCounts>

    /** `PATCH /activities/:id.json` with only `name`: the name as saved, or a 422 with `fields.name`. */
    suspend fun nameActivity(id: Long, name: String): ApiResult<String>
}

@Serializable
private data class SavedName(val name: String)

/** Talks to the server through the shared client (bearer token, User-Agent, 401 handling: #60). */
class HttpDashboardApi(
    private val client: OkHttpClient,
    baseUrl: String,
) : DashboardApi {
    private val base = baseUrl.toHttpUrl()

    // The root route takes no `.json` extension: the Accept header picks the format.
    override suspend fun dashboard() = call(request("/").build()) { ApiJson.decodeFromString<Dashboard>(it) }

    override suspend fun notifications() =
        call(request("/notifications.json").build()) { ApiJson.decodeFromString<NotificationCounts>(it) }

    override suspend fun nameActivity(id: Long, name: String): ApiResult<String> {
        val body = FormBody.Builder().add("activity[name]", name).build()
        return call(request("/activities/$id.json").patch(body).build()) { ApiJson.decodeFromString<SavedName>(it).name }
    }

    private fun request(path: String) = Request.Builder()
        .url(base.newBuilder().encodedPath(path).build())
        .header("Accept", "application/json")

    private suspend fun <T> call(request: Request, decode: (String) -> T): ApiResult<T> =
        withContext(Dispatchers.IO) {
            try {
                client.newCall(request).execute().use { response ->
                    val text = response.body.string()
                    if (response.isSuccessful) {
                        ApiResult.Ok(decode(text))
                    } else {
                        ApiResult.Failed(failure(response.code, text))
                    }
                }
            } catch (_: IOException) {
                ApiResult.Failed(ApiFailure.network())
            } catch (_: SerializationException) {
                ApiResult.Failed(ApiFailure(0, "invalid_response", "Réponse inattendue du serveur."))
            }
        }

    private fun failure(status: Int, text: String): ApiFailure = try {
        val error = ApiJson.decodeFromString<ApiErrorEnvelope>(text).error
        ApiFailure(status, error.code, error.message, error.fields.orEmpty())
    } catch (_: SerializationException) {
        ApiFailure(status, "http_$status", "Une erreur est survenue.")
    }
}
