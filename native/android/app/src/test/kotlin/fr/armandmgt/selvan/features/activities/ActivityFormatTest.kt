package fr.armandmgt.selvan.features.activities

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test
import java.time.ZoneId

class ActivityFormatTest {
    @Test
    fun `formats SI values for display`() {
        assertEquals("42,5 km", ActivityFormat.distance(42500.5))
        assertNull(ActivityFormat.distance(null))
        assertEquals("1 h 50", ActivityFormat.duration(6600))
        assertEquals("45 min", ActivityFormat.duration(2700))
        assertEquals("320 m", ActivityFormat.elevation(320.0))
        assertNull(ActivityFormat.elevation(null))
        assertNull(ActivityFormat.elevation(0.0))
    }

    private val paris = ZoneId.of("Europe/Paris")

    @Test
    fun `subtitle joins place and date`() {
        val ride = ActivitySummary(1, "Sortie", "bike", "2026-01-10T09:00:00+01:00", location = "Paris")

        assertEquals("Paris · 10 janv. 2026", ActivityFormat.subtitle(ride, paris))
        assertEquals("10 janv. 2026", ActivityFormat.subtitle(ride.copy(location = null), paris))
    }

    @Test
    fun `dates are the instant's day in the given zone, whatever offset the server sent`() {
        assertEquals("10 janv. 2026", ActivityFormat.date("2026-01-09T23:30:00Z", paris))
        assertEquals("10 janv. 2026", ActivityFormat.date("2026-01-10T00:30:00+01:00", paris))
        assertEquals("9 janv. 2026", ActivityFormat.date("2026-01-09T23:30:00Z", ZoneId.of("America/New_York")))
    }

    @Test
    fun `an unreadable timestamp gives no date`() {
        assertEquals("", ActivityFormat.date("not a date", paris))
    }
}
