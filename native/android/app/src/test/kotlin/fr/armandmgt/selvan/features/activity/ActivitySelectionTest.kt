package fr.armandmgt.selvan.features.activity

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Test

class ActivitySelectionTest {
    private val streams = ActivityStreams(
        elapsedS = listOf(0, 4, 8, 12),
        coordinate = listOf(listOf(2.0, 48.0), listOf(2.1, 48.1), null, listOf(2.3, 48.3)),
    )
    private val selection = ActivitySelection.from(streams)
    private val map = ActivityMapModel(
        trackGeoJson = "{}",
        bounds = MapBounds(2.0, 48.0, 2.3, 48.3),
    ).let {
        // The real map model, with its timeline, from the golden files.
        ActivityMapModel.from(Golden.show(), Golden.streams()) ?: it
    }

    @Test
    fun `scrub index maps to the coordinate at that index`() {
        assertEquals(LngLat(2.1, 48.1), selection.markerAt(1))
    }

    @Test
    fun `scrub index with a null coordinate has no marker`() {
        assertNull(selection.markerAt(2))
    }

    @Test
    fun `no index or an out of range index has no marker`() {
        assertNull(selection.markerAt(null))
        assertNull(selection.markerAt(99))
    }

    @Test
    fun `range between two indices is elapsed seconds in order`() {
        assertEquals(4..12, selection.rangeBetween(3, 1))
    }

    @Test
    fun `applying a scrub puts the marker on the map and clearing removes it`() {
        val full = ActivitySelection.from(Golden.streams())
        val with = full.applyTo(map, SelectionState(scrubIndex = 3))
        assertEquals(LngLat(Golden.streams().coordinate[3]!![0], Golden.streams().coordinate[3]!![1]), with.scrubPoint)
        assertNull(full.applyTo(with, SelectionState()).scrubPoint)
    }

    @Test
    fun `applying a range highlights that part of the route`() {
        val full = ActivitySelection.from(Golden.streams())
        val with = full.applyTo(map, SelectionState(rangeS = 10..60))
        assertEquals(10..60, with.highlightedRange)
        assertNotNull(with.highlightGeoJson)
        assertNull(full.applyTo(with, SelectionState()).highlightedRange)
    }

    @Test
    fun `elevation profile scrub maps a fraction back to a stream index`() {
        val profile = ElevationProfile(
            distances = listOf(0.0, 100.0, 200.0),
            altitudes = listOf(10.0, 20.0, 15.0),
            indices = listOf(2, 5, 9),
        )
        assertEquals(2, profile.indexAt(0f))
        assertEquals(5, profile.indexAt(0.5f))
        assertEquals(9, profile.indexAt(1.4f))
    }
}
