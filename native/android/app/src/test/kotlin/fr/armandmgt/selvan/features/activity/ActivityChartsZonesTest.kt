package fr.armandmgt.selvan.features.activity

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Test

class ActivityChartsZonesTest {
    @Test
    fun `picker options only exist for series with data`() {
        val streams = Golden.streams().let { it.copy(power = List(it.elapsedS.size) { null }, cadence = emptyList()) }
        val charts = MetricCharts.from(streams)!!
        assertEquals(listOf(ChartMetric.Speed, ChartMetric.HeartRate), charts.series.map { it.metric })
    }

    @Test
    fun `no series at all means no chart`() {
        val n = Golden.streams().elapsedS.size
        val empty = Golden.streams().copy(
            speed = List(n) { null }, cadence = List(n) { null }, power = List(n) { null }, heartRate = List(n) { null },
        )
        assertNull(MetricCharts.from(empty))
    }

    @Test
    fun `speed is shown in km per hour and x values are stream indices`() {
        val streams = ActivityStreams(
            elapsedS = listOf(0, 1, 2),
            speed = listOf(10.0, null, 5.0),
        )
        val speed = MetricCharts.from(streams)!!.series.single()
        assertEquals(listOf(0, 2), speed.indices)
        assertEquals(listOf(36.0, 18.0), speed.values)
    }

    @Test
    fun `effort score rounds and carries its band and the forme path`() {
        val effort = EffortScoreModel.from(EffortScoreJson(87.5, "harder", "heart_rate"))!!
        assertEquals(88, effort.value)
        assertEquals("Plus dur que d'habitude", effort.bandLabel)
        assertEquals("/forme", effort.path())
        assertNull(EffortScoreModel.from(null))
    }

    @Test
    fun `zones come from the golden document`() {
        val zones = ActivityDetailModel.from(Golden.show(), Golden.streams()).zones
        val hr = zones.heartRate!!
        assertEquals(5, hr.rows.size)
        assertEquals("< 114", hr.rows[0].range)
        assertEquals("114–133", hr.rows[1].range)
        assertEquals("≥ 171", hr.rows[4].range)
        assertEquals("—", hr.rows[0].time)
        assertEquals(22, hr.rows[1].percent)
        assertEquals(7, zones.power!!.rows.size)
        assertNull(zones.heartRateHint)
        assertNull(zones.powerHint)
    }

    @Test
    fun `missing zones with sensor data show the settings hints`() {
        val zones = ZonesModel.from(Golden.showNoGps())
        assertNotNull(zones.powerHint)
        assertEquals("/user", zones.powerHint!!.path)
    }

    @Test
    fun `no sensors means no zones and no hints`() {
        val zones = ZonesModel.from(Golden.showNoSensors())
        assertNull(zones.heartRate)
        assertNull(zones.heartRateHint)
        assertNull(zones.powerHint)
    }
}
