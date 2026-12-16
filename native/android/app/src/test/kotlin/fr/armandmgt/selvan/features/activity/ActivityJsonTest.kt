package fr.armandmgt.selvan.features.activity

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class ActivityJsonTest {
    @Test
    fun `decodes the full activity golden file`() {
        val a = Golden.show()
        assertEquals(9001L, a.id)
        assertEquals("bike", a.sport)
        assertEquals("cycling", a.sportCategory)
        assertEquals("2026-01-10T08:00:00Z", a.startTime)
        assertEquals("Paris", a.location)
        assertEquals(5000.0, a.distance!!, 0.0)
        assertEquals(120, a.movingTime)
        assertEquals(41.667, a.avgSpeed!!, 0.0)
        assertEquals(150, a.avgHeartRate)
        assertEquals(180.0, a.normalizedPower!!, 0.0)
        assertEquals("Super sortie", a.description)
        assertEquals(GearRef(411629426, "Vélo de course", "bike"), a.gear)
        assertEquals(2, a.track!!.coordinates.size)
        assertEquals(listOf(2.35, 48.85), a.track!!.coordinates.first())
    }

    @Test
    fun `decodes the no GPS golden file`() {
        val a = Golden.showNoGps()
        assertNull(a.track)
        assertNull(a.gear)
        assertNull(a.description)
        assertNull(a.normalizedPower)
    }

    @Test
    fun `decodes the no sensors golden file`() {
        val a = Golden.showNoSensors()
        assertNull(a.avgHeartRate)
        assertNull(a.avgPower)
        assertNull(a.avgCadence)
        assertNotNull(a.track)
    }

    @Test
    fun `decodes the streams golden file with aligned series`() {
        val s = Golden.streams()
        assertEquals(925, s.elapsedS.size)
        assertEquals(s.elapsedS.size, s.coordinate.size)
        assertEquals(s.elapsedS.size, s.altitude.size)
        assertEquals(0, s.elapsedS.first())
        assertTrue(s.altitude.any { it != null })
    }
}
