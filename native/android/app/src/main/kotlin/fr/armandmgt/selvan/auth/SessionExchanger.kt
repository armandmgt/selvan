package fr.armandmgt.selvan.auth

import kotlinx.serialization.SerializationException
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import okhttp3.HttpUrl
import okhttp3.OkHttpClient
import okhttp3.Request
import java.io.IOException

/** `GET /session.json`: the bearer token for the signed-in webview session. */
@Serializable
data class SessionExchangeResponse(val token: String, val user: JsonObject? = null) {
    companion object {
        private val json = Json { ignoreUnknownKeys = true }
        fun decode(body: String): SessionExchangeResponse = json.decodeFromString(body)
    }
}

sealed interface ExchangeResult {
    data class Token(val token: String) : ExchangeResult

    /** No webview cookie, or the server refused it: the user must sign in again. */
    data object CookieRejected : ExchangeResult

    /** The server answered 426: this build is too old. */
    data object UpgradeRequired : ExchangeResult

    /** Network or server trouble. Says nothing about the session. */
    data object Failed : ExchangeResult
}

/**
 * Swaps the webview cookie for a bearer token. Single-flight: concurrent callers
 * queue on one lock, and each re-reads the store once it gets in. A caller whose
 * [staleToken] no longer matches the stored one (another caller already
 * exchanged) takes the fresh token instead of calling the server again.
 *
 * [client] must not carry the bearer interceptor: the endpoint refuses bearer callers.
 */
class SessionExchanger(
    private val baseUrl: HttpUrl,
    private val client: OkHttpClient,
    private val cookies: CookieSource,
    private val store: TokenStore,
) {
    private val lock = Any()

    fun exchange(staleToken: String?): ExchangeResult = synchronized(lock) {
        store.read()?.let { current -> if (current != staleToken) return ExchangeResult.Token(current) }

        val url = baseUrl.newBuilder().addPathSegments("session.json").build()
        val cookie = cookies.cookieHeader(url.toString()) ?: return ExchangeResult.CookieRejected
        val request = Request.Builder()
            .url(url)
            .header("Cookie", cookie)
            .header("Accept", "application/json")
            .build()
        try {
            client.newCall(request).execute().use { response ->
                when (response.code) {
                    200 -> {
                        val token = SessionExchangeResponse.decode(response.body.string()).token
                        store.write(token)
                        ExchangeResult.Token(token)
                    }
                    401 -> ExchangeResult.CookieRejected
                    426 -> ExchangeResult.UpgradeRequired
                    else -> ExchangeResult.Failed
                }
            }
        } catch (_: IOException) {
            ExchangeResult.Failed
        } catch (_: SerializationException) {
            ExchangeResult.Failed
        }
    }
}
