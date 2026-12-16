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

/** Create, update, show and import_gpx against the #79 golden files. */
class PlannerRoutesApiTest {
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

    private val draft = RouteDraft("Boucle", "gravel_ride", listOf(Coord(2.35, 48.85), Coord(2.36, 48.86)))

    @Test
    fun createDecodesTheGoldenIdAndPostsTheDraftAsJson() {
        server.enqueue(MockResponse().setResponseCode(201).setBody(golden("planned_route_create")))
        val result = runBlocking { api.create(draft) }
        assertEquals(SaveResult.Saved(1), result)

        val request = server.takeRequest()
        assertEquals("POST", request.method)
        assertEquals("/planned_routes", request.path)
        assertTrue(request.getHeader("Content-Type")!!.startsWith("application/json"))
        val body = Json.parseToJsonElement(request.body.readUtf8()).jsonObject["planned_route"]!!.jsonObject
        assertEquals("Boucle", body["name"]!!.jsonPrimitive.content)
        assertEquals("gravel_ride", body["sport"]!!.jsonPrimitive.content)
        val first = body["waypoints"]!!.jsonArray[0].jsonArray
        assertEquals(2.35, first[0].jsonPrimitive.content.toDouble(), 0.0)
        assertEquals(48.85, first[1].jsonPrimitive.content.toDouble(), 0.0)
        assertEquals(2, body["waypoints"]!!.jsonArray.size)
    }

    @Test
    fun updateSendsAPatchToTheRoute() {
        server.enqueue(MockResponse().setBody(golden("planned_route_create")))
        assertEquals(SaveResult.Saved(1), runBlocking { api.update(980190962, draft) })
        val request = server.takeRequest()
        assertEquals("PATCH", request.method)
        assertEquals("/planned_routes/980190962", request.path)
    }

    @Test
    fun saveAsNewPostsTheDraftToTheCopyAndDecodesTheGolden() {
        server.enqueue(MockResponse().setResponseCode(201).setBody(golden("planned_route_copy")))
        assertEquals(SaveResult.Saved(1), runBlocking { api.copy(980190962, draft) })
        val request = server.takeRequest()
        assertEquals("POST", request.method)
        assertEquals("/planned_routes/980190962/copy", request.path)
        assertEquals("application/json", request.getHeader("Accept"))
        val body = Json.parseToJsonElement(request.body.readUtf8()).jsonObject["planned_route"]!!.jsonObject
        assertEquals("Boucle", body["name"]!!.jsonPrimitive.content)
        assertEquals("gravel_ride", body["sport"]!!.jsonPrimitive.content)
        assertEquals(2, body["waypoints"]!!.jsonArray.size)
    }

    @Test
    fun aValidationEnvelopeBecomesAFailure() {
        server.enqueue(
            MockResponse().setResponseCode(422)
                .setBody("""{"error":{"code":"validation_failed","message":"Données invalides.","fields":{"name":["blank"]}}}"""),
        )
        assertEquals(SaveResult.Failure("validation_failed", "Données invalides."), runBlocking { api.create(draft) })
    }

    @Test
    fun aRoutingFailureOnSaveKeepsItsCode() {
        server.enqueue(MockResponse().setResponseCode(502).setBody("""{"error":{"code":"routing_failed","message":"Le routage a échoué."}}"""))
        assertEquals(SaveResult.Failure("routing_failed", "Le routage a échoué."), runBlocking { api.create(draft) })
    }

    @Test
    fun showDecodesTheGoldenEditorDocument() {
        server.enqueue(MockResponse().setBody(golden("planned_route_show")))
        val route = (runBlocking { api.load(980190962) } as LoadResult.Loaded).route
        assertEquals("/planned_routes/980190962.json", server.takeRequest().path)
        assertEquals(980190962L, route.id)
        assertEquals("Boucle Vincennes", route.name)
        assertEquals("bike", route.sport)
        assertEquals(listOf(Coord(2.3522, 48.8566), Coord(2.4322, 48.8366)), route.waypoints)
        assertEquals(3, route.coordinates.size)
        assertEquals(12500.0, route.distanceMeters, 0.0)
        assertEquals(75.0, route.elevationGainMeters, 0.0)
        assertEquals(listOf(0.0 to 35.0, 6000.0 to 60.0, 12500.0 to 40.0), route.elevationSamples)
    }

    @Test
    fun anotherUsersRouteIsNotFound() {
        server.enqueue(MockResponse().setResponseCode(404).setBody(golden("error_not_found")))
        assertEquals("not_found", (runBlocking { api.load(1) } as LoadResult.Failure).code)
    }

    @Test
    fun importPostsTheFileAsMultipartAndDecodesTheGolden() {
        server.enqueue(MockResponse().setBody(golden("planned_route_import_gpx")))
        val result = runBlocking { api.importGpx("sortie.gpx", "<gpx/>".toByteArray()) } as ImportResult.Imported
        assertEquals(6, result.waypoints.size)
        assertEquals(Coord(2.3522, 48.8566), result.waypoints.first())
        assertEquals("Boucle planifiée", result.name)

        val request = server.takeRequest()
        assertEquals("POST", request.method)
        assertEquals("/planned_routes/import_gpx", request.path)
        assertTrue(request.getHeader("Content-Type")!!.startsWith("multipart/form-data"))
        val body = request.body.readUtf8()
        assertTrue(body.contains("name=\"gpx_source\"; filename=\"sortie.gpx\""))
        assertTrue(body.contains("<gpx/>"))
    }

    @Test
    fun aGpxErrorEnvelopeBecomesAFailure() {
        server.enqueue(MockResponse().setResponseCode(422).setBody("""{"error":{"code":"gpx_no_points","message":"Ce fichier GPX ne contient pas de tracé."}}"""))
        val failure = runBlocking { api.importGpx("a.gpx", ByteArray(0)) } as ImportResult.Failure
        assertEquals("gpx_no_points", failure.code)
        assertEquals("Ce fichier GPX ne contient pas de tracé.", failure.message)
    }

    @Test
    fun aDroppedConnectionIsANetworkFailureEverywhere() {
        repeat(3) { server.enqueue(MockResponse().setSocketPolicy(SocketPolicy.DISCONNECT_AT_START)) }
        assertEquals(PlannerApi.CODE_NETWORK, (runBlocking { api.create(draft) } as SaveResult.Failure).code)
        assertEquals(PlannerApi.CODE_NETWORK, (runBlocking { api.load(1) } as LoadResult.Failure).code)
        assertEquals(PlannerApi.CODE_NETWORK, (runBlocking { api.importGpx("a.gpx", ByteArray(0)) } as ImportResult.Failure).code)
    }
}
