package app.selvan.features.dashboard

import kotlinx.coroutines.runBlocking
import okhttp3.OkHttpClient
import okhttp3.mockwebserver.MockResponse
import okhttp3.mockwebserver.MockWebServer
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test

class HttpDashboardApiTest {
    private lateinit var server: MockWebServer
    private lateinit var api: HttpDashboardApi

    @Before
    fun setUp() {
        server = MockWebServer().also { it.start() }
        api = HttpDashboardApi(OkHttpClient(), server.url("/").toString())
    }

    @After
    fun tearDown() = server.shutdown()

    private fun json(code: Int, body: String) =
        MockResponse().setResponseCode(code).setHeader("Content-Type", "application/json").setBody(body)

    @Test
    fun `fetches and decodes the dashboard golden`() = runBlocking {
        server.enqueue(json(200, Golden.read("dashboard_show")))

        val result = api.dashboard() as ApiResult.Ok

        assertEquals(4, result.value.periods.size)
        val request = server.takeRequest()
        assertEquals("GET", request.method)
        assertEquals("/", request.path)
        assertEquals("application/json", request.getHeader("Accept"))
    }

    @Test
    fun `fetches the badge counts`() = runBlocking {
        server.enqueue(json(200, Golden.read("notifications_show")))

        val result = api.notifications() as ApiResult.Ok

        assertEquals(2, result.value.total)
        assertEquals("/notifications.json", server.takeRequest().path)
    }

    @Test
    fun `naming patches only the name and accepts the 200 golden`() = runBlocking {
        server.enqueue(json(200, Golden.read("activity_update_name")))

        val result = api.nameActivity(9000013, "Ma sortie")

        assertEquals("Ma sortie", (result as ApiResult.Ok).value)
        val request = server.takeRequest()
        assertEquals("PATCH", request.method)
        assertEquals("/activities/9000013.json", request.path)
        assertEquals("activity%5Bname%5D=Ma%20sortie", request.body.readUtf8().replace("+", "%20"))
    }

    @Test
    fun `a 422 carries the envelope's fields`() = runBlocking {
        server.enqueue(
            json(
                422,
                """{"error":{"code":"validation_failed","message":"Certaines informations ne sont pas valides.","fields":{"name":["blank"]}}}""",
            ),
        )

        val failure = (api.nameActivity(1, "") as ApiResult.Failed).failure

        assertEquals(422, failure.status)
        assertEquals("validation_failed", failure.code)
        assertEquals(listOf("blank"), failure.fields["name"])
    }

    @Test
    fun `a non-envelope error body still fails cleanly`() = runBlocking {
        server.enqueue(MockResponse().setResponseCode(500).setBody("<html>boom</html>"))

        val failure = (api.dashboard() as ApiResult.Failed).failure

        assertEquals(500, failure.status)
        assertEquals("http_500", failure.code)
    }

    @Test
    fun `an unreachable server is a network failure`() = runBlocking {
        server.shutdown()

        val failure = (api.dashboard() as ApiResult.Failed).failure

        assertEquals("network", failure.code)
    }
}
