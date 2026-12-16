package fr.armandmgt.selvan.features.activities

import kotlinx.coroutines.runBlocking
import okhttp3.OkHttpClient
import okhttp3.mockwebserver.MockResponse
import okhttp3.mockwebserver.MockWebServer
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Before
import org.junit.Test
import java.io.File

/** The Rails golden files (test/fixtures/api) are the contract; the decoder reads them as committed. */
class ActivitiesApiTest {
    private val server = MockWebServer()

    @Before fun start() = server.start()

    @After fun stop() = server.shutdown()

    private fun golden(name: String) = File("../../../test/fixtures/api/$name.json").readText()

    @Test
    fun `decodes the first page golden`() {
        val page = OkHttpActivitiesApi.decode(golden("activities_index_first_page"))

        assertEquals(2, page.activities.size)
        val ride = page.activities.first()
        assertEquals(584175246L, ride.id)
        assertEquals("Sortie du matin", ride.name)
        assertEquals("bike", ride.sport)
        assertEquals("2026-01-10T08:00:00Z", ride.startTime)
        assertEquals("Paris", ride.location)
        assertEquals(42500.5, ride.distance!!, 0.0)
        assertEquals(6600L, ride.movingTime)
        assertEquals(320.0, ride.totalElevationGain!!, 0.0)
        assertNull(page.activities.last().totalElevationGain)
        assertEquals("WyIyMDI2LTAxLTA4VDE3OjMwOjAwLjAwMFoiLDg1Njk0MDQ0XQ", page.nextPage)
    }

    @Test
    fun `decodes an offset timestamp as the same instant`() {
        val page = OkHttpActivitiesApi.decode(
            golden("activities_index_first_page").replace("2026-01-10T08:00:00Z", "2026-01-10T09:00:00+01:00"),
        )

        val ride = page.activities.first()
        assertEquals("2026-01-10T09:00:00+01:00", ride.startTime)
        assertEquals("Paris · 10 janv. 2026", ActivityFormat.subtitle(ride, java.time.ZoneId.of("Europe/Paris")))
    }

    @Test
    fun `decodes the following page golden as the last page`() {
        val page = OkHttpActivitiesApi.decode(golden("activities_index_following_page"))

        assertEquals(true, page.activities.isNotEmpty())
        assertNull(page.nextPage)
    }

    @Test
    fun `decodes the empty golden`() {
        val page = OkHttpActivitiesApi.decode(golden("activities_index_empty"))

        assertEquals(emptyList<ActivitySummary>(), page.activities)
        assertNull(page.nextPage)
    }

    @Test
    fun `requests the first page without a cursor and the next one with it`() = runBlocking {
        server.enqueue(MockResponse().setBody(golden("activities_index_first_page")))
        server.enqueue(MockResponse().setBody(golden("activities_index_following_page")))
        val api = OkHttpActivitiesApi(OkHttpClient(), server.url("/").toString())

        val first = api.page(null)
        api.page(first.nextPage)

        assertEquals("/activities.json", server.takeRequest().path)
        assertEquals("/activities.json?page=${first.nextPage}", server.takeRequest().path)
    }

    @Test
    fun `a non-success status throws with the status`() {
        server.enqueue(MockResponse().setResponseCode(500))
        val api = OkHttpActivitiesApi(OkHttpClient(), server.url("/").toString())

        val error = assertThrows(ApiException::class.java) { runBlocking { api.page(null) } }

        assertEquals(500, error.status)
    }
}
