package fr.armandmgt.selvan.features.activity

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class ActivityDetailModelTest {
    @Test
    fun `full activity shows header, gear, description, metrics, map and elevation`() {
        val m = ActivityDetailModel.from(Golden.show(), Golden.streams())
        assertEquals("Sortie 9001", m.title)
        assertEquals("samedi 10 janvier 2026 · Paris", m.subtitle)
        assertEquals("/gears/411629426", m.gear!!.path())
        assertEquals("Super sortie", m.description)
        assertEquals(
            listOf(
                "Distance" to "5 km",
                "Durée de déplacement" to "2 min 00",
                "Dénivelé positif" to "120 m",
                "Vitesse moyenne" to "150 km/h",
                "Vitesse max" to "45 km/h",
                "FC moyenne" to "150 bpm",
                "FC max" to "179 bpm",
                "Puissance moyenne" to "198 W",
                "Puissance pondérée" to "180 W",
                "Puissance max" to "245 W",
                "Cadence moyenne" to "85 rpm",
            ),
            m.metrics.map { it.label to it.value },
        )
        assertNotNull(m.map)
        assertNotNull(m.elevation)
    }

    @Test
    fun `no GPS hides the map but keeps the elevation profile`() {
        val m = ActivityDetailModel.from(Golden.showNoGps(), Golden.streams())
        assertNull(m.map)
        assertNull(m.gear)
        assertNull(m.description)
        assertNotNull(m.elevation)
    }

    @Test
    fun `no sensors drops the sensor metrics`() {
        val m = ActivityDetailModel.from(Golden.showNoSensors(), Golden.streams())
        val labels = m.metrics.map { it.label }
        assertEquals(listOf("Distance", "Durée de déplacement", "Dénivelé positif", "Vitesse moyenne", "Vitesse max"), labels)
        assertNotNull(m.map)
    }

    @Test
    fun `no altitude data hides the elevation chart`() {
        val streams = Golden.streams().let { it.copy(altitude = List(it.elapsedS.size) { null }) }
        assertNull(ActivityDetailModel.from(Golden.show(), streams).elevation)
    }

    @Test
    fun `running activities show a pace instead of a speed`() {
        val run = Golden.show().copy(sport = "run", sportCategory = "running", avgSpeed = 1000.0 / 300, avgCadence = 170)
        val values = ActivityDetailModel.from(run, Golden.streams()).metrics.associate { it.label to it.value }
        assertEquals("5:00 /km", values["Allure moyenne"])
        assertFalse("Vitesse moyenne" in values)
        assertEquals("170 spm", values["Cadence moyenne"])
    }

    @Test
    fun `blank name falls back and missing place is left out`() {
        val m = ActivityDetailModel.from(Golden.show().copy(name = " ", location = null), Golden.streams())
        assertEquals("Activité", m.title)
        assertEquals("samedi 10 janvier 2026", m.subtitle)
    }

    @Test
    fun `elevation only keeps samples with both altitude and distance`() {
        val e = ActivityDetailModel.from(Golden.show(), Golden.streams()).elevation!!
        assertEquals(e.distances.size, e.altitudes.size)
        assertTrue(e.maxAltitude >= e.minAltitude)
    }
}
