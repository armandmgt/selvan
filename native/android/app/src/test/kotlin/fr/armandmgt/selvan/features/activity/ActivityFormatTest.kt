package fr.armandmgt.selvan.features.activity

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test
import java.time.ZoneId

class ActivityFormatTest {
    @Test fun `distance in km with French decimals`() {
        assertEquals("5 km", ActivityFormat.distance(5000.0))
        assertEquals("12,35 km", ActivityFormat.distance(12345.0))
    }

    @Test fun `duration reads 1 h 23`() {
        assertEquals("1 h 23", ActivityFormat.duration(4980))
        assertEquals("2 h 05", ActivityFormat.duration(7500))
        assertEquals("45 min 05", ActivityFormat.duration(2705))
        assertEquals("42 s", ActivityFormat.duration(42))
    }

    @Test fun `speed converts m per s to km per h`() {
        assertEquals("30 km/h", ActivityFormat.speed(30 / 3.6))
        assertEquals("45 km/h", ActivityFormat.speed(12.5))
    }

    @Test fun `pace per km`() {
        assertEquals("5:00 /km", ActivityFormat.pace(1000.0 / 300))
        assertNull(ActivityFormat.pace(0.0))
    }

    private val paris = ZoneId.of("Europe/Paris")

    @Test fun `French date in the given zone`() {
        assertEquals("samedi 10 janvier 2026", ActivityFormat.date("2026-01-10T09:00:00+01:00", paris))
        assertEquals("samedi 10 janvier 2026", ActivityFormat.date("2026-01-09T23:30:00Z", paris))
        assertEquals("samedi 10 janvier 2026", ActivityFormat.date("2026-01-10T00:30:00+01:00", paris))
        assertEquals("vendredi 9 janvier 2026", ActivityFormat.date("2026-01-09T23:30:00Z", ZoneId.of("America/New_York")))
    }

    @Test fun `an unreadable timestamp gives no date`() {
        assertNull(ActivityFormat.date("not a date", paris))
    }

    @Test fun `power and cadence`() {
        assertEquals("180 W", ActivityFormat.power(180.0))
        assertEquals("85 rpm", ActivityFormat.cadence(85, running = false))
        assertEquals("170 spm", ActivityFormat.cadence(170, running = true))
    }
}
