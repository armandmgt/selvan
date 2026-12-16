package fr.armandmgt.selvan.auth

import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.withContext
import okhttp3.Authenticator
import okhttp3.HttpUrl.Companion.toHttpUrl
import okhttp3.Interceptor
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.Response
import okhttp3.Route

enum class AuthState {
    SignedOut,
    SignedIn,

    /** The server answered 426: show the "update the app" screen. */
    UpdateRequired,
}

/**
 * Owns the bearer token and the one OkHttp [client] every native screen uses.
 * Activities observe [state] and swap their root; nothing else decides that.
 */
class AuthSession(
    baseUrl: String,
    private val store: TokenStore,
    private val cookies: CookieSource,
    build: Int,
    base: OkHttpClient = OkHttpClient(),
) {
    private val root = baseUrl.toHttpUrl()
    private val userAgent = "Selvan-Android/$build"
    private val _state = MutableStateFlow(if (store.read() != null) AuthState.SignedIn else AuthState.SignedOut)
    val state: StateFlow<AuthState> = _state.asStateFlow()

    private val exchanger = SessionExchanger(
        baseUrl = baseUrl.toHttpUrl(),
        client = base.newBuilder()
            .addInterceptor(UserAgentInterceptor(userAgent))
            .addInterceptor(UpgradeInterceptor(::onUpgradeRequired))
            .build(),
        cookies = cookies,
        store = store,
    )

    /** Every native API call goes through this client. */
    val client: OkHttpClient = base.newBuilder()
        .addInterceptor(UserAgentInterceptor(userAgent))
        .addInterceptor(BearerInterceptor(store))
        .addInterceptor(UpgradeInterceptor(::onUpgradeRequired))
        .authenticator(ReExchangeAuthenticator())
        .build()

    /**
     * Sign-in: swap the webview cookie for a token and switch to the tabs.
     * Single-flight, so a native screen loading at the same time just waits.
     */
    suspend fun signIn(): Boolean = withContext(Dispatchers.IO) {
        handle(exchanger.exchange(staleToken = null)) is ExchangeResult.Token
    }

    /**
     * Ends the server session (best effort: an unreachable server must not trap
     * the user signed in), then signs out locally.
     */
    suspend fun signOut() {
        withContext(Dispatchers.IO) {
            runCatching {
                val request = Request.Builder().url(root.resolve("/session")!!).delete().build()
                client.newBuilder().followRedirects(false).build().newCall(request).execute().close()
            }
        }
        signOutLocally()
    }

    /** Deletes the token and the webview cookies, then flips to the sign-in root. */
    fun signOutLocally() {
        store.clear()
        cookies.clear()
        _state.value = AuthState.SignedOut
    }

    private fun onUpgradeRequired() {
        _state.value = AuthState.UpdateRequired
    }

    private fun handle(result: ExchangeResult): ExchangeResult {
        when (result) {
            is ExchangeResult.Token -> if (_state.value == AuthState.SignedOut) _state.value = AuthState.SignedIn
            ExchangeResult.CookieRejected -> signOutLocally()
            ExchangeResult.UpgradeRequired -> onUpgradeRequired()
            ExchangeResult.Failed -> Unit
        }
        return result
    }

    /** On a 401: one re-exchange and retry; a second 401 on the retry signs out. */
    private inner class ReExchangeAuthenticator : Authenticator {
        override fun authenticate(route: Route?, response: Response): Request? {
            if (response.priorResponse?.code == 401) {
                signOutLocally()
                return null
            }
            val used = response.request.header("Authorization")?.removePrefix("Bearer ")
            val result = handle(exchanger.exchange(staleToken = used))
            return (result as? ExchangeResult.Token)?.let {
                response.request.newBuilder().header("Authorization", "Bearer ${it.token}").build()
            }
        }
    }
}

class UserAgentInterceptor(private val userAgent: String) : Interceptor {
    override fun intercept(chain: Interceptor.Chain): Response =
        chain.proceed(chain.request().newBuilder().header("User-Agent", userAgent).build())
}

class BearerInterceptor(private val store: TokenStore) : Interceptor {
    override fun intercept(chain: Interceptor.Chain): Response {
        val token = store.read() ?: return chain.proceed(chain.request())
        return chain.proceed(chain.request().newBuilder().header("Authorization", "Bearer $token").build())
    }
}

class UpgradeInterceptor(private val onUpgradeRequired: () -> Unit) : Interceptor {
    override fun intercept(chain: Interceptor.Chain): Response {
        val response = chain.proceed(chain.request())
        if (response.code == 426) onUpgradeRequired()
        return response
    }
}
