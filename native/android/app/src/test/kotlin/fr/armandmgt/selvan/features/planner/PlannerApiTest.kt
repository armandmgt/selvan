package fr.armandmgt.selvan.features.planner

import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import okhttp3.OkHttpClient
import okhttp3.mockwebserver.MockResponse
import okhttp3.mockwebserver.MockWebServer
import okhttp3.mockwebserver.SocketPolicy
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import java.io.File

/** Decodes the committed golden files, the same ones the server tests are compared to. */
class PlannerApiTest {
    private lateinit var server: MockWebServer
    private lateinit var api: PlannerApi

    @Before
    fun setUp() {
        server = MockWebServer().also { it.start() }
        api = PlannerApi(OkHttpClient(), server.url("/"))
    }

    @After
    fun tearDown() = server.shutdown()

    private fun golden(name: String) = File("../../../test/fixtures/api/$name.json").readText()

    private fun preview(sport: String = "bike", points: List<Coord> = listOf(Coord(2.35, 48.85), Coord(2.36, 48.86))) =
        runBlocking { api.preview(sport, points) }

    @Test
    fun decodesTheGoldenPreview() {
        server.enqueue(MockResponse().setBody(golden("planned_route_preview")))
        val route = (preview() as PreviewResult.Success).route
        assertEquals(listOf(Coord(2.35, 48.85), Coord(2.36, 48.86)), route.coordinates)
        assertEquals(1234.0, route.distanceMeters, 0.0)
        assertEquals(42.0, route.elevationGainMeters, 0.0)
        assertEquals(listOf(0.0 to 10.0, 1331.0 to 20.0), route.elevationSamples)
    }

    @Test
    fun postsSportAndLngLatWaypointsAsJson() {
        server.enqueue(MockResponse().setBody(golden("planned_route_preview")))
        preview(sport = "gravel_ride")
        val request = server.takeRequest()
        assertEquals("POST", request.method)
        assertEquals("/planned_routes/preview", request.path)
        assertTrue(request.getHeader("Content-Type")!!.startsWith("application/json"))
        val body = Json.parseToJsonElement(request.body.readUtf8()).jsonObject
        assertEquals("gravel_ride", body["sport"]!!.jsonPrimitive.content)
        val first = body["waypoints"]!!.jsonArray[0].jsonArray
        assertEquals(2.35, first[0].jsonPrimitive.content.toDouble(), 0.0)
        assertEquals(48.85, first[1].jsonPrimitive.content.toDouble(), 0.0)
    }

    @Test
    fun anErrorEnvelopeBecomesAFailureWithItsFrenchMessage() {
        server.enqueue(
            MockResponse().setResponseCode(422)
                .setBody("""{"error":{"code":"no_route","message":"Aucun itinéraire trouvé."}}"""),
        )
        assertEquals(PreviewResult.Failure("no_route", "Aucun itinéraire trouvé."), preview())
    }

    @Test
    fun theGoldenUnauthenticatedEnvelopeDecodes() {
        server.enqueue(MockResponse().setResponseCode(401).setBody(golden("error_unauthenticated")))
        val failure = preview() as PreviewResult.Failure
        assertEquals("unauthenticated", failure.code)
        assertEquals("Votre session a expiré. Reconnectez-vous.", failure.message)
    }

    @Test
    fun aBodyThatIsNotJsonStillFails() {
        server.enqueue(MockResponse().setResponseCode(502).setBody("<html>bad gateway</html>"))
        assertEquals("http_502", (preview() as PreviewResult.Failure).code)
    }

    @Test
    fun aDroppedConnectionIsANetworkFailure() {
        server.enqueue(MockResponse().setSocketPolicy(SocketPolicy.DISCONNECT_AT_START))
        assertEquals(PlannerApi.CODE_NETWORK, (preview() as PreviewResult.Failure).code)
    }
}
