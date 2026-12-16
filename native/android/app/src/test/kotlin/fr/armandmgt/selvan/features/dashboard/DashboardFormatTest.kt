package fr.armandmgt.selvan.features.dashboard

import org.junit.Assert.assertEquals
import org.junit.Test
import java.time.ZoneId

class DashboardFormatTest {
    private fun buckets(vararg distances: Double) =
        distances.mapIndexed { i, d -> Bucket("2026-01-%02d".format(i + 1), d) }

    @Test
    fun `bars scale to the tallest bucket and highlight the current one`() {
        val bars = DashboardFormat.bars(buckets(0.0, 10_000.0, 45_000.0))

        assertEquals(listOf(BarState.Empty, BarState.Active, BarState.Current), bars.map { it.state })
        assertEquals(1f, bars[2].height, 0.0001f)
        assertEquals(10_000f / 45_000f, bars[1].height, 0.0001f)
    }

    @Test
    fun `a tiny or empty bucket keeps the 6 percent stub`() {
        val bars = DashboardFormat.bars(buckets(0.0, 10.0, 100_000.0))

        assertEquals(0.06f, bars[0].height, 0f)
        assertEquals(0.06f, bars[1].height, 0f)
    }

    @Test
    fun `an empty current bucket is a neutral stub, not highlighted`() {
        val bars = DashboardFormat.bars(buckets(5_000.0, 0.0))

        assertEquals(BarState.Active, bars[0].state)
        assertEquals(BarState.Empty, bars[1].state)
    }

    @Test
    fun `no distance at all yields only stubs`() {
        val bars = DashboardFormat.bars(buckets(0.0, 0.0, 0.0))

        assertEquals(setOf(BarState.Empty), bars.map { it.state }.toSet())
        assertEquals(setOf(0.06f), bars.map { it.height }.toSet())
    }

    @Test
    fun `period labels come from the key and the bucket starts`() {
        val dashboard = Golden.dashboard()
        fun labels(key: PeriodKey) = DashboardFormat.labels(dashboard.period(key)!!)

        val week = labels(PeriodKey.Week)
        assertEquals("Distance · cette semaine", week.hero)
        assertEquals("semaines actives", week.activeUnit)
        assertEquals(12, week.totalBuckets)
        assertEquals("12 dernières semaines", week.chart)
        assertEquals("il y a 12 sem.", week.rangeStart)
        assertEquals("cette sem.", week.rangeEnd)

        val month = labels(PeriodKey.Month)
        assertEquals("il y a 12 mois", month.rangeStart)
        assertEquals("ce mois", month.rangeEnd)
        assertEquals("12 derniers mois", month.chart)

        val year = labels(PeriodKey.Year)
        assertEquals("5 dernières années", year.chart)
        assertEquals("2022", year.rangeStart)
        assertEquals("2026", year.rangeEnd)

        val all = labels(PeriodKey.All)
        assertEquals("Distance · depuis le début", all.hero)
        assertEquals(null, all.totalBuckets)
        assertEquals("par année", all.chart)
        assertEquals("2025", all.rangeStart)
        assertEquals("2026", all.rangeEnd)
    }

    @Test
    fun `numbers use the web's formats`() {
        assertEquals("1 234", DashboardFormat.grouped(1234))
        assertEquals("12", DashboardFormat.grouped(12))
        assertEquals("145", DashboardFormat.kilometers(144_600.0))
        assertEquals("0h", DashboardFormat.hours(0))
        assertEquals("2h00", DashboardFormat.hours(7200))
        assertEquals("5h07", DashboardFormat.hours(5 * 3600L + 7 * 60))
        assertEquals("30 h", DashboardFormat.hours(30 * 3600L))
        assertEquals("Sortie", DashboardFormat.sorties(1))
        assertEquals("Sorties", DashboardFormat.sorties(0))
        assertEquals("50 km", DashboardFormat.recordDistance(50_000.0))
        assertEquals("54,0 km/h", DashboardFormat.recordSpeed(15.0))
        assertEquals("350%", DashboardFormat.deltaLabel(-350))
    }

    @Test
    fun `an awaiting-name row reads its date in the given zone`() {
        val row = AwaitingName(1, "bike", "2026-01-09T23:30:00Z", distance = 42_000.0)

        assertEquals("10 janv. 2026 · 42 km", DashboardFormat.awaitingNameHeader(row, ZoneId.of("Europe/Paris")))
        assertEquals("9 janv. 2026 · 42 km", DashboardFormat.awaitingNameHeader(row, ZoneId.of("America/New_York")))
        assertEquals("10 janv. 2026", DashboardFormat.awaitingNameHeader(row.copy(distance = null), ZoneId.of("Europe/Paris")))
    }

    @Test
    fun `running records omit elevation`() {
        val records = Golden.dashboard().records
        assertEquals(
            listOf("Plus longue distance", "Dénivelé max", "Vitesse max"),
            DashboardLabels.recordRows(records.cycling!!, showElevation = true).map { it.label },
        )
        val running = DashboardLabels.recordRows(records.running!!, showElevation = false)
        assertEquals(listOf("Plus longue distance", "Vitesse max"), running.map { it.label })
        assertEquals("/activities/9000011", running.first().path)
    }

    @Test
    fun `an overdue component reads as progress against its interval`() {
        val component = Golden.dashboard().overdueComponents.single()
        assertEquals("Bike · chain — 130 / 100 km", DashboardLabels.component(component))
    }
}
