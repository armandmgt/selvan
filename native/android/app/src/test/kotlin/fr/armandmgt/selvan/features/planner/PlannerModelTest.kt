package fr.armandmgt.selvan.features.planner

import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.cancel
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.util.concurrent.CopyOnWriteArrayList
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit

/** 1 degree = 1000 px, north up, origin at (lng 0, lat 50). */
class FakeProjection : Projection {
    override fun toScreen(coord: Coord) = ScreenPoint((coord.lng * 1000).toFloat(), ((50 - coord.lat) * 1000).toFloat())
    override fun toCoord(point: ScreenPoint) = Coord(point.x / 1000.0, 50 - point.y / 1000.0)
}

private class FakeSource(var result: PreviewResult = PreviewResult.Failure("none", "none")) : PreviewSource {
    val calls = CopyOnWriteArrayList<Pair<String, List<Coord>>>()
    var latch = CountDownLatch(0)

    override suspend fun preview(sport: String, waypoints: List<Coord>): PreviewResult {
        calls += sport to waypoints
        latch.countDown()
        return result
    }
}

class PlannerModelTest {
    private val scope = CoroutineScope(Dispatchers.Default)
    private val source = FakeSource()
    private val model = PlannerModel(scope, source, debounceMs = 0)
    private val projection = FakeProjection()

    private val a = Coord(1.0, 49.0)
    private val b = Coord(2.0, 49.0)
    private val c = Coord(3.0, 49.0)
    private val d = Coord(4.0, 49.0)

    private val waypoints get() = model.state.value.waypoints

    @After
    fun tearDown() {
        scope.cancel()
    }

    private fun awaitPreview(block: () -> Unit) {
        source.latch = CountDownLatch(1)
        block()
        assertTrue("preview was not requested", source.latch.await(5, TimeUnit.SECONDS))
        // Let the result land in the state.
        val deadline = System.currentTimeMillis() + 5000
        while (model.state.value.status == PreviewStatus.Routing && System.currentTimeMillis() < deadline) Thread.sleep(5)
    }

    // --- edits and history ---

    @Test
    fun addAppendsAndNamesTheAction() {
        model.add(a)
        model.add(b)
        assertEquals(listOf(a, b), waypoints)
        assertEquals("ajout #2", model.state.value.lastAction)
    }

    @Test
    fun moveReplacesOneWaypointAndIgnoresABadIndex() {
        model.add(a); model.add(b)
        model.move(1, c)
        model.move(7, d)
        assertEquals(listOf(a, c), waypoints)
    }

    @Test
    fun insertPlacesTheWaypointAtTheSlot() {
        model.add(a); model.add(c)
        model.insert(1, b)
        assertEquals(listOf(a, b, c), waypoints)
        assertEquals("insertion #2", model.state.value.lastAction)
    }

    @Test
    fun removeDropsOneWaypoint() {
        model.add(a); model.add(b); model.add(c)
        model.remove(1)
        assertEquals(listOf(a, c), waypoints)
    }

    @Test
    fun clearEmptiesTheListAndIsOneUndoStep() {
        model.add(a); model.add(b)
        model.clear()
        assertTrue(waypoints.isEmpty())
        model.undo()
        assertEquals(listOf(a, b), waypoints)
    }

    @Test
    fun undoAndRedoWalkEveryKindOfEdit() {
        model.add(a)
        model.add(c)
        model.insert(1, b)
        model.move(0, d)
        model.remove(2)
        model.importWaypoints(listOf(a, d))
        val timeline = listOf(
            emptyList(), listOf(a), listOf(a, c), listOf(a, b, c), listOf(d, b, c), listOf(d, b), listOf(a, d),
        )
        for (expected in timeline.reversed().drop(1)) {
            model.undo()
            assertEquals(expected, waypoints)
        }
        assertFalse(model.state.value.canUndo)
        for (expected in timeline.drop(1)) {
            model.redo()
            assertEquals(expected, waypoints)
        }
        assertFalse(model.state.value.canRedo)
    }

    @Test
    fun aFreshEditDropsTheRedoStack() {
        model.add(a); model.add(b)
        model.undo()
        assertTrue(model.state.value.canRedo)
        model.add(c)
        assertFalse(model.state.value.canRedo)
        model.redo()
        assertEquals(listOf(a, c), waypoints)
    }

    @Test
    fun anEditThatChangesNothingIsNotRecorded() {
        model.add(a)
        model.move(0, a)
        model.importWaypoints(listOf(a))
        model.undo()
        assertTrue(waypoints.isEmpty())
        assertFalse(model.state.value.canUndo)
    }

    @Test
    fun historyKeepsTheLast50Steps() {
        repeat(60) { model.add(Coord(it.toDouble(), 0.0)) }
        var undone = 0
        while (model.state.value.canUndo) { model.undo(); undone++ }
        assertEquals(50, undone)
        assertEquals(10, waypoints.size)
    }

    @Test
    fun gpxImportReplacesWaypointsAsOneUndoStepAndAsksForAFit() {
        model.add(a)
        model.importWaypoints(listOf(b, c, d))
        assertEquals(listOf(b, c, d), waypoints)
        assertTrue(model.state.value.pendingFit)
        model.fitHandled()
        assertFalse(model.state.value.pendingFit)
        model.undo()
        assertEquals(listOf(a), waypoints)
    }

    // --- selection ---

    @Test
    fun togglingAHandleSelectsThenDeselectsIt() {
        model.add(a); model.add(b)
        model.toggleSelection(1)
        assertEquals(1, model.state.value.selectedIndex)
        model.toggleSelection(1)
        assertNull(model.state.value.selectedIndex)
    }

    @Test
    fun deleteSelectedRemovesItAndClearsTheSelection() {
        model.add(a); model.add(b); model.add(c)
        model.toggleSelection(1)
        model.deleteSelected()
        assertEquals(listOf(a, c), waypoints)
        assertNull(model.state.value.selectedIndex)
        assertEquals("suppression #2", model.state.value.lastAction)
    }

    @Test
    fun movingTheSelectedWaypointKeepsItSelected() {
        model.add(a); model.add(b)
        model.toggleSelection(1)
        model.move(1, c)
        assertEquals(1, model.state.value.selectedIndex)
    }

    @Test
    fun undoingTheSelectedWaypointAwayDropsTheSelection() {
        model.add(a); model.add(b)
        model.toggleSelection(1)
        model.undo()
        assertNull(model.state.value.selectedIndex)
    }

    // --- drag / rubber band ---

    @Test
    fun dragShowsARubberBandFromBothNeighboursAndMovesOnlyOnRelease() {
        model.add(a); model.add(b); model.add(c)
        val finger = Coord(2.5, 48.0)
        model.dragTo(1, finger)
        assertEquals(listOf(a, finger, c), model.state.value.rubberBand)
        assertEquals(listOf(a, b, c), waypoints)
        model.endDrag()
        assertEquals(listOf(a, finger, c), waypoints)
        assertTrue(model.state.value.rubberBand.isEmpty())
    }

    @Test
    fun rubberBandFromAnEndpointHasOneNeighbour() {
        model.add(a); model.add(b)
        val finger = Coord(0.5, 48.0)
        model.dragTo(0, finger)
        assertEquals(listOf(finger, b), model.state.value.rubberBand)
    }

    @Test
    fun aDragIsOneUndoStepAndACancelledDragIsNone() {
        model.add(a); model.add(b)
        model.dragTo(1, c)
        model.dragTo(1, d)
        model.endDrag()
        assertEquals(listOf(a, d), waypoints)
        model.undo()
        assertEquals(listOf(a, b), waypoints)
        model.dragTo(1, c)
        model.cancelDrag()
        assertEquals(listOf(a, b), waypoints)
        assertTrue(model.state.value.rubberBand.isEmpty())
    }

    // --- insertion index ---

    // Waypoints a, b, c sit on a route that runs through them in order.
    private val route = (0..30).map { Coord(1.0 + it * 0.1, 49.0) }

    @Test
    fun insertionIndexBracketsAPointBetweenTwoWaypoints() {
        val wps = listOf(a, b, c)
        assertEquals(1, insertionIndex(Coord(1.5, 49.001), wps, route))
        assertEquals(2, insertionIndex(Coord(2.5, 49.001), wps, route))
    }

    @Test
    fun insertionIndexAppendsWithoutARouteOrPastTheEnd() {
        assertEquals(3, insertionIndex(Coord(1.5, 49.0), listOf(a, b, c), emptyList()))
        assertEquals(2, insertionIndex(Coord(3.5, 49.0), listOf(a, b), route))
    }

    @Test
    fun theModelsInsertionIndexUsesItsRouteAndWaypoints() {
        source.result = PreviewResult.Success(PreviewRoute(route, 1.0, 1.0, emptyList()))
        awaitPreview { model.add(a); model.add(b); model.add(c) }
        assertEquals(2, model.insertionIndex(Coord(2.5, 49.0)))
    }

    // --- screen-space hit test ---

    private val line = listOf(Coord(1.0, 49.0), Coord(2.0, 49.0)) // y = 1000, x 1000..2000

    @Test
    fun lineHitIsWithinTheToleranceInScreenSpace() {
        assertTrue(lineHit(ScreenPoint(1500f, 1000f), line, projection, 54f))
        assertTrue(lineHit(ScreenPoint(1500f, 1053f), line, projection, 54f))
        assertFalse(lineHit(ScreenPoint(1500f, 1055f), line, projection, 54f))
    }

    @Test
    fun lineHitMeasuresToTheSegmentEndsNotTheInfiniteLine() {
        assertTrue(lineHit(ScreenPoint(2030f, 1000f), line, projection, 54f))
        assertFalse(lineHit(ScreenPoint(2100f, 1000f), line, projection, 54f))
    }

    @Test
    fun lineHitIsFalseWithoutARoute() {
        assertFalse(lineHit(ScreenPoint(0f, 0f), emptyList(), projection, 1000f))
        assertFalse(lineHit(ScreenPoint(1000f, 1000f), listOf(a), projection, 1000f))
    }

    @Test
    fun tapOnTheLineInsertsAtTheRightSlotAndTapElsewhereDeselects() {
        source.result = PreviewResult.Success(PreviewRoute(route, 1.0, 1.0, emptyList()))
        awaitPreview { model.add(a); model.add(c) }
        model.toggleSelection(0)

        model.tap(ScreenPoint(2000f, 3000f), projection, 54f) // far from the line
        assertNull(model.state.value.selectedIndex)
        assertEquals(listOf(a, c), waypoints)

        model.tap(ScreenPoint(2000f, 1020f), projection, 54f) // on it
        assertEquals(3, waypoints.size)
        assertEquals(1, waypoints.indexOfFirst { it.lng == 2.0 })
    }

    @Test
    fun tapNeverInsertsBeforeThereAreTwoWaypoints() {
        model.add(a)
        model.tap(ScreenPoint(1000f, 1000f), projection, 54f)
        assertEquals(listOf(a), waypoints)
    }

    // --- long press ---

    @Test
    fun longPressAppendsAtThePoint() {
        assertTrue(model.longPress(ScreenPoint(1500f, 1000f), projection, 24f))
        assertEquals(listOf(Coord(1.5, 49.0)), waypoints)
    }

    @Test
    fun longPressOnAHandleIsIgnored() {
        model.add(a)
        assertFalse(model.longPress(ScreenPoint(1010f, 1010f), projection, 24f))
        assertEquals(listOf(a), waypoints)
        assertTrue(model.longPress(ScreenPoint(1100f, 1000f), projection, 24f))
        assertEquals(2, waypoints.size)
    }

    // --- preview ---

    @Test
    fun previewRefetchesAfterEachChangeAndFillsTheState() {
        source.result = PreviewResult.Success(PreviewRoute(route, 1234.0, 42.0, listOf(0.0 to 10.0, 1331.0 to 20.0)))
        model.add(a)
        assertTrue(source.calls.isEmpty())
        awaitPreview { model.add(b) }
        val s = model.state.value
        assertEquals(listOf("bike" to listOf(a, b)), source.calls.toList())
        assertEquals(route, s.route)
        assertEquals(1234.0, s.distanceMeters)
        assertEquals(42.0, s.elevationGainMeters)
        assertEquals(PreviewStatus.Ok, s.status)
        assertEquals(1, s.previewCount)
    }

    @Test
    fun fewerThanTwoWaypointsClearsTheRoute() {
        source.result = PreviewResult.Success(PreviewRoute(route, 1.0, 1.0, emptyList()))
        awaitPreview { model.add(a); model.add(b) }
        model.remove(1)
        assertTrue(model.state.value.route.isEmpty())
        assertNull(model.state.value.distanceMeters)
    }

    @Test
    fun aFailedPreviewKeepsTheWaypointsAndShowsTheServerMessage() {
        source.result = PreviewResult.Failure("no_route", "Aucun itinéraire trouvé.")
        awaitPreview { model.add(a); model.add(b) }
        val s = model.state.value
        assertEquals(PreviewStatus.Failed, s.status)
        assertEquals("Aucun itinéraire trouvé.", s.error)
        assertEquals(listOf(a, b), s.waypoints)
        model.dismissError()
        assertNull(model.state.value.error)
    }

    @Test
    fun theSportIsSentWithThePreview() {
        source.result = PreviewResult.Success(PreviewRoute(route, 1.0, 1.0, emptyList()))
        model.sport = "run"
        awaitPreview { model.add(a); model.add(b) }
        assertEquals("run", source.calls.single().first)
    }

    @Test
    fun summaryGivesMaestroTheStateAsText() {
        source.result = PreviewResult.Success(PreviewRoute(route, 1.0, 1.0, emptyList()))
        awaitPreview { model.add(a); model.add(b) }
        model.toggleSelection(1)
        assertEquals("2 points · tracé ${route.size} · sélection #2 · ajout #2 · ok #1", model.state.value.summary)
    }
}
