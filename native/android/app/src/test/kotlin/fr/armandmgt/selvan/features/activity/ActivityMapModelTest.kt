package fr.armandmgt.selvan.features.activity

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class ActivityMapModelTest {
    private val model = ActivityMapModel.from(Golden.show(), Golden.streams())!!

    @Test
    fun `track is a GeoJSON LineString feature fitted by the bounds`() {
        val feature = Json.parseToJsonElement(model.trackGeoJson).jsonObject
        assertEquals("Feature", feature["type"]!!.jsonPrimitive.content)
        val geometry = feature["geometry"]!!.jsonObject
        assertEquals("LineString", geometry["type"]!!.jsonPrimitive.content)
        assertEquals(2, geometry["coordinates"]!!.jsonArray.size)
        assertEquals(MapBounds(west = 2.35, south = 48.85, east = 2.35595, north = 48.85357), model.bounds)
    }

    @Test
    fun `no track means no map model`() {
        assertNull(ActivityMapModel.from(Golden.showNoGps(), Golden.streams()))
        val onePoint = Golden.show().copy(track = Track(coordinates = listOf(listOf(2.0, 48.0))))
        assertNull(ActivityMapModel.from(onePoint, Golden.streams()))
    }

    @Test
    fun `scrub point snaps to the closest located sample and clears`() {
        val streams = Golden.streams()
        val i = streams.coordinate.indexOfFirst { it != null }
        val at = streams.elapsedS[i]!!
        val expected = streams.coordinate[i]!!
        assertEquals(LngLat(expected[0], expected[1]), model.scrubbedTo(at).scrubPoint)
        assertNotNull(model.scrubbedTo(at + 1).scrubPoint)
        assertNull(model.scrubbedTo(at).scrubbedTo(null).scrubPoint)
    }

    @Test
    fun `highlighting a range draws the matching sub line and clears`() {
        val highlighted = model.highlighting(10, 50)
        assertEquals(10..50, highlighted.highlightedRange)
        val coords = Json.parseToJsonElement(highlighted.highlightGeoJson!!)
            .jsonObject["geometry"]!!.jsonObject["coordinates"]!!.jsonArray
        assertTrue(coords.size >= 2)
        val cleared = highlighted.highlighting(null, null)
        assertNull(cleared.highlightedRange)
        assertNull(cleared.highlightGeoJson)
    }
}
