package fr.armandmgt.selvan.features.activity

import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.withContext
import kotlinx.serialization.SerializationException
import okhttp3.HttpUrl.Companion.toHttpUrl
import okhttp3.OkHttpClient
import okhttp3.Request
import java.io.IOException

sealed interface ActivityLoad {
    data class Loaded(val document: ActivityDocument, val streams: ActivityStreams) : ActivityLoad
    data object NotFound : ActivityLoad

    /** Network, server or decoding trouble; the screen offers a retry. */
    data object Failed : ActivityLoad
}

/**
 * Loads an activity's detail. [client] is `AuthSession.client`: it carries the
 * bearer token, the User-Agent and the 401/426 handling.
 */
class ActivityApi(private val client: OkHttpClient, baseUrl: String) {
    private val base = baseUrl.toHttpUrl()

    /** Fires `show` and `streams` together; both must succeed. */
    suspend fun load(id: Long): ActivityLoad = coroutineScope {
        val show = async { get("activities/$id.json") }
        val streams = async { get("activities/$id/streams.json") }
        val showResult = show.await()
        val streamsResult = streams.await()
        if (showResult is Fetch.Missing || streamsResult is Fetch.Missing) return@coroutineScope ActivityLoad.NotFound
        if (showResult !is Fetch.Body || streamsResult !is Fetch.Body) return@coroutineScope ActivityLoad.Failed
        try {
            ActivityLoad.Loaded(ActivityDocument.decode(showResult.text), ActivityStreams.decode(streamsResult.text))
        } catch (_: SerializationException) {
            ActivityLoad.Failed
        }
    }

    private sealed interface Fetch {
        data class Body(val text: String) : Fetch
        data object Missing : Fetch
        data object Error : Fetch
    }

    private suspend fun get(path: String): Fetch = withContext(Dispatchers.IO) {
        val request = Request.Builder()
            .url(base.newBuilder().addPathSegments(path).build())
            .header("Accept", "application/json")
            .build()
        try {
            client.newCall(request).execute().use { response ->
                when {
                    response.code == 404 -> Fetch.Missing
                    response.isSuccessful -> Fetch.Body(response.body.string())
                    else -> Fetch.Error
                }
            }
        } catch (_: IOException) {
            Fetch.Error
        }
    }
}
