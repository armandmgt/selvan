package fr.armandmgt.selvan.auth

import kotlinx.coroutines.runBlocking
import okhttp3.Request
import okhttp3.mockwebserver.Dispatcher
import okhttp3.mockwebserver.MockResponse
import okhttp3.mockwebserver.MockWebServer
import okhttp3.mockwebserver.RecordedRequest
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import java.io.File
import java.util.concurrent.CountDownLatch
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicInteger

class FakeTokenStore(var token: String? = null) : TokenStore {
    override fun read() = token
    override fun write(token: String) { this.token = token }
    override fun clear() { token = null }
}

class FakeCookieSource(var cookie: String? = "session_id=abc") : CookieSource {
    var cleared = false
    override fun cookieHeader(url: String) = cookie
    override fun clear() { cookie = null; cleared = true }
}

class AuthSessionTest {
    private lateinit var server: MockWebServer
    private lateinit var store: FakeTokenStore
    private lateinit var cookies: FakeCookieSource
    private lateinit var session: AuthSession

    @Before
    fun setUp() {
        server = MockWebServer()
        server.start()
        store = FakeTokenStore()
        cookies = FakeCookieSource()
        session = AuthSession(server.url("/").toString(), store, cookies, build = 42)
    }

    @After
    fun tearDown() {
        server.shutdown()
    }

    private fun exchangeBody(token: String) = """{"token":"$token","user":{"id":1}}"""

    private fun get(path: String = "/activities/1.json") =
        session.client.newCall(Request.Builder().url(server.url(path)).build()).execute()

    @Test
    fun attachesBearerAndUserAgent() {
        store.token = "T1"
        server.enqueue(MockResponse().setBody("{}"))

        get().use { assertEquals(200, it.code) }

        val recorded = server.takeRequest()
        assertEquals("Bearer T1", recorded.getHeader("Authorization"))
        assertEquals("Selvan-Android/42", recorded.getHeader("User-Agent"))
    }

    @Test
    fun noTokenSendsNoAuthorizationHeader() {
        server.enqueue(MockResponse().setBody("{}"))
        get().close()
        assertNull(server.takeRequest().getHeader("Authorization"))
    }

    @Test
    fun a401TriggersOneReExchangeAndRetry() {
        store.token = "OLD"
        server.enqueue(MockResponse().setResponseCode(401))
        server.enqueue(MockResponse().setBody(exchangeBody("NEW")))
        server.enqueue(MockResponse().setBody("{}"))

        get().use { assertEquals(200, it.code) }

        val first = server.takeRequest()
        assertEquals("Bearer OLD", first.getHeader("Authorization"))
        val exchange = server.takeRequest()
        assertEquals("/session.json", exchange.path)
        assertEquals("session_id=abc", exchange.getHeader("Cookie"))
        assertNull(exchange.getHeader("Authorization"))
        assertEquals("Selvan-Android/42", exchange.getHeader("User-Agent"))
        val retry = server.takeRequest()
        assertEquals("Bearer NEW", retry.getHeader("Authorization"))
        assertEquals("NEW", store.token)
        assertEquals(AuthState.SignedIn, session.state.value)
    }

    @Test
    fun aSecond401SignsOut() {
        store.token = "OLD"
        server.enqueue(MockResponse().setResponseCode(401))
        server.enqueue(MockResponse().setBody(exchangeBody("NEW")))
        server.enqueue(MockResponse().setResponseCode(401))

        get().use { assertEquals(401, it.code) }

        assertEquals(3, server.requestCount)
        assertNull(store.token)
        assertTrue(cookies.cleared)
        assertEquals(AuthState.SignedOut, session.state.value)
    }

    @Test
    fun aRejectedCookieSignsOut() {
        store.token = "OLD"
        server.enqueue(MockResponse().setResponseCode(401))
        server.enqueue(MockResponse().setResponseCode(401))

        get().use { assertEquals(401, it.code) }

        assertEquals(2, server.requestCount)
        assertNull(store.token)
        assertEquals(AuthState.SignedOut, session.state.value)
    }

    @Test
    fun concurrent401sCauseOneExchange() {
        store.token = "OLD"
        val exchanges = AtomicInteger()
        val arrived = CountDownLatch(3)
        server.dispatcher = object : Dispatcher() {
            override fun dispatch(request: RecordedRequest): MockResponse = when {
                request.path == "/session.json" -> {
                    exchanges.incrementAndGet()
                    Thread.sleep(200)
                    MockResponse().setBody(exchangeBody("NEW"))
                }
                request.getHeader("Authorization") == "Bearer NEW" -> MockResponse().setBody("{}")
                else -> {
                    // Hold every stale request until all three are in flight.
                    arrived.countDown()
                    arrived.await(5, TimeUnit.SECONDS)
                    MockResponse().setResponseCode(401)
                }
            }
        }

        val pool = Executors.newFixedThreadPool(3)
        val codes = (1..3).map { pool.submit<Int> { get("/activities/$it.json").use { r -> r.code } } }
        assertEquals(listOf(200, 200, 200), codes.map { it.get(15, TimeUnit.SECONDS) })
        pool.shutdown()

        assertEquals(1, exchanges.get())
        assertEquals("NEW", store.token)
    }

    @Test
    fun a426SurfacesTheUpdateState() {
        store.token = "T1"
        server.enqueue(MockResponse().setResponseCode(426).setBody("""{"error":{"code":"upgrade_required"}}"""))

        get().use { assertEquals(426, it.code) }

        assertEquals(AuthState.UpdateRequired, session.state.value)
        assertEquals("T1", store.token)
    }

    @Test
    fun signInExchangesTheCookieOnce() = runBlocking {
        server.enqueue(MockResponse().setBody(exchangeBody("T1")))

        assertTrue(session.signIn())

        assertEquals("T1", store.token)
        assertEquals(AuthState.SignedIn, session.state.value)
        assertEquals(1, server.requestCount)
    }

    @Test
    fun signInWithoutACookieSignsOutWithoutCallingTheServer() = runBlocking {
        cookies.cookie = null

        assertFalse(session.signIn())

        assertEquals(0, server.requestCount)
        assertEquals(AuthState.SignedOut, session.state.value)
    }

    @Test
    fun signOutDeletesTheServerSessionThenSignsOutLocally() = runBlocking {
        store.token = "T1"
        val signedIn = AuthSession(server.url("/").toString(), store, cookies, build = 1)
        server.enqueue(MockResponse().setResponseCode(303).setHeader("Location", "/session/new"))

        signedIn.signOut()

        val recorded = server.takeRequest()
        assertEquals("DELETE", recorded.method)
        assertEquals("/session", recorded.path)
        assertEquals("Bearer T1", recorded.getHeader("Authorization"))
        assertEquals(1, server.requestCount)
        assertNull(store.token)
        assertEquals(AuthState.SignedOut, signedIn.state.value)
    }

    @Test
    fun signOutStillSignsOutLocallyWhenTheServerIsUnreachable() = runBlocking {
        store.token = "T1"
        val signedIn = AuthSession(server.url("/").toString(), store, cookies, build = 1)
        server.shutdown()

        signedIn.signOut()

        assertNull(store.token)
        assertEquals(AuthState.SignedOut, signedIn.state.value)
    }

    @Test
    fun signOutLocallyDeletesTokenAndCookies() {
        store.token = "T1"
        val signedIn = AuthSession(server.url("/").toString(), store, cookies, build = 1)
        assertEquals(AuthState.SignedIn, signedIn.state.value)

        signedIn.signOutLocally()

        assertNull(store.token)
        assertTrue(cookies.cleared)
        assertEquals(AuthState.SignedOut, signedIn.state.value)
    }

    @Test
    fun fileTokenStoreRoundTripsAndForgetsUndecryptableFiles() {
        val file = File.createTempFile("token", ".bin")
        val reverse = object : TokenCipher {
            override fun encrypt(plain: ByteArray) = plain.reversedArray()
            override fun decrypt(sealed: ByteArray) = sealed.reversedArray()
        }
        val fileStore = FileTokenStore(file, reverse)
        assertNull(fileStore.read().also { file.delete() })

        fileStore.write("secret")
        assertEquals("secret", fileStore.read())
        assertFalse(String(file.readBytes()).contains("secret"))

        val broken = object : TokenCipher {
            override fun encrypt(plain: ByteArray) = plain
            override fun decrypt(sealed: ByteArray): ByteArray = throw IllegalStateException("key lost")
        }
        assertNull(FileTokenStore(file, broken).read())
        assertFalse(file.exists())
    }

    @Test
    fun decodesTheSessionExchangeGoldenFile() {
        val body = javaClass.getResource("/api/session_show.json")!!.readText()
        assertEquals("tok_golden_example", SessionExchangeResponse.decode(body).token)
    }
}
