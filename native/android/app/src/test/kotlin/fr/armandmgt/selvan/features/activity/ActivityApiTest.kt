package fr.armandmgt.selvan.features.activity

import kotlinx.coroutines.runBlocking
import okhttp3.OkHttpClient
import okhttp3.mockwebserver.Dispatcher
import okhttp3.mockwebserver.MockResponse
import okhttp3.mockwebserver.MockWebServer
import okhttp3.mockwebserver.RecordedRequest
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test

class ActivityApiTest {
    private lateinit var server: MockWebServer
    private lateinit var api: ActivityApi
    private var show = { MockResponse().setBody(Golden.read("activity_show")) }
    private var streams = { MockResponse().setBody(Golden.read("activity_streams_long")) }

    @Before
    fun setUp() {
        server = MockWebServer()
        server.dispatcher = object : Dispatcher() {
            override fun dispatch(request: RecordedRequest): MockResponse = when (request.path) {
                "/activities/9001.json" -> show()
                "/activities/9001/streams.json" -> streams()
                else -> MockResponse().setResponseCode(404)
            }
        }
        server.start()
        api = ActivityApi(OkHttpClient(), server.url("/").toString())
    }

    @After
    fun tearDown() = server.shutdown()

    @Test
    fun `loads show and streams`() = runBlocking {
        val result = api.load(9001) as ActivityLoad.Loaded
        assertEquals(9001L, result.document.id)
        assertEquals(925, result.streams.elapsedS.size)
        val requests = listOf(server.takeRequest(), server.takeRequest())
        assertEquals(
            setOf("/activities/9001.json", "/activities/9001/streams.json"),
            requests.map { it.path }.toSet(),
        )
        requests.forEach { assertEquals("application/json", it.getHeader("Accept")) }
    }

    @Test
    fun `404 is not found, from either call`() = runBlocking {
        assertEquals(ActivityLoad.NotFound, api.load(1))
        show = { MockResponse().setBody(Golden.read("error_not_found")).setResponseCode(404) }
        assertEquals(ActivityLoad.NotFound, api.load(9001))
    }

    @Test
    fun `server errors and bad bodies fail`() = runBlocking {
        streams = { MockResponse().setResponseCode(500) }
        assertEquals(ActivityLoad.Failed, api.load(9001))
        streams = { MockResponse().setBody("not json") }
        assertEquals(ActivityLoad.Failed, api.load(9001))
    }

    @Test
    fun `unreachable server fails`() = runBlocking {
        server.shutdown()
        assertTrue(api.load(9001) is ActivityLoad.Failed)
    }
}
