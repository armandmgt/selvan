package fr.armandmgt.selvan.features.activity

import fr.armandmgt.selvan.features.dashboard.ApiFailure
import fr.armandmgt.selvan.features.dashboard.ApiResult
import fr.armandmgt.selvan.features.dashboard.ApiErrorEnvelope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.SerializationException
import okhttp3.FormBody
import okhttp3.HttpUrl.Companion.toHttpUrl
import okhttp3.OkHttpClient
import okhttp3.Request
import java.io.IOException

/** `PATCH /activities/:id.json` with `visibility`: the new visibility and the link it implies. */
@Serializable
data class VisibilityUpdate(
    val visibility: String,
    @SerialName("share_url") val shareUrl: String? = null,
)

/** The writes the activity detail makes (ADR 0009). Failures carry the envelope's French `message`. */
interface ActivityActionsApi {
    suspend fun setVisibility(id: Long, visibility: Visibility): ApiResult<VisibilityUpdate>

    /** `DELETE /activities/:id.json`: 204. */
    suspend fun delete(id: Long): ApiResult<Unit>

    /** `PATCH /best_efforts/:id.json` with `best_effort[removed]=true` (Retirer). */
    suspend fun removeBestEffort(id: Long): ApiResult<Unit>

    /** `PATCH /best_efforts/:id.json` with `best_effort[removed]=false` (Rétablir). */
    suspend fun restoreBestEffort(id: Long): ApiResult<Unit>
}

class HttpActivityActionsApi(private val client: OkHttpClient, baseUrl: String) : ActivityActionsApi {
    private val base = baseUrl.toHttpUrl()

    override suspend fun setVisibility(id: Long, visibility: Visibility): ApiResult<VisibilityUpdate> {
        val body = FormBody.Builder().add("activity[visibility]", visibility.wire).build()
        return call(request("/activities/$id.json").patch(body).build()) { ApiJson.decodeFromString(it) }
    }

    override suspend fun delete(id: Long) = call(request("/activities/$id.json").delete().build()) { }

    override suspend fun removeBestEffort(id: Long) = setRemoved(id, true)

    override suspend fun restoreBestEffort(id: Long) = setRemoved(id, false)

    private suspend fun setRemoved(id: Long, removed: Boolean): ApiResult<Unit> {
        val body = FormBody.Builder().add("best_effort[removed]", removed.toString()).build()
        return call(request("/best_efforts/$id.json").patch(body).build()) { }
    }

    private fun request(path: String) = Request.Builder()
        .url(base.newBuilder().encodedPath(path).build())
        .header("Accept", "application/json")

    private suspend fun <T> call(request: Request, decode: (String) -> T): ApiResult<T> =
        withContext(Dispatchers.IO) {
            try {
                client.newCall(request).execute().use { response ->
                    val text = response.body.string()
                    if (response.isSuccessful) ApiResult.Ok(decode(text)) else ApiResult.Failed(failure(response.code, text))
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
