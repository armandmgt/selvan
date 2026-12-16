package fr.armandmgt.selvan.features.planner

import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.util.concurrent.CopyOnWriteArrayList

private class RecordingPreview : PreviewSource {
    val calls = CopyOnWriteArrayList<List<Coord>>()
    override suspend fun preview(sport: String, waypoints: List<Coord>): PreviewResult {
        calls += waypoints
        return PreviewResult.Failure("none", "none")
    }
}

private class FakeStore : RouteStore {
    var created: RouteDraft? = null
    var updated: Pair<Long, RouteDraft>? = null
    var copied: Pair<Long, RouteDraft>? = null
    var saveResult: SaveResult = SaveResult.Saved(7)
    var importResult: ImportResult = ImportResult.Imported(emptyList(), null)
    var loadResult: LoadResult = LoadResult.Failure("not_found", "Introuvable.")
    var imported: Pair<String, Int>? = null

    override suspend fun create(draft: RouteDraft): SaveResult {
        created = draft
        return saveResult
    }

    override suspend fun update(id: Long, draft: RouteDraft): SaveResult {
        updated = id to draft
        return saveResult
    }

    override suspend fun copy(id: Long, draft: RouteDraft): SaveResult {
        copied = id to draft
        return saveResult
    }

    override suspend fun load(id: Long) = loadResult

    override suspend fun importGpx(filename: String, bytes: ByteArray): ImportResult {
        imported = filename to bytes.size
        return importResult
    }
}

/** Save, GPX import and edit in the planner model; the scope is unconfined, so every launch finishes before the call returns. */
class PlannerSaveModelTest {
    private val preview = RecordingPreview()
    private val store = FakeStore()
    private val model = PlannerModel(CoroutineScope(Dispatchers.Unconfined), preview, store = store, debounceMs = 0)

    private val a = Coord(1.0, 49.0)
    private val b = Coord(2.0, 49.0)
    private val c = Coord(3.0, 49.5)

    private val state get() = model.state.value

    @Test
    fun saveCreatesWithTheNameSportAndWaypoints() {
        model.add(a); model.add(b)
        model.sport = "gravel_ride"
        model.setName("  Boucle du dimanche ")
        model.save()
        assertEquals(RouteDraft("Boucle du dimanche", "gravel_ride", listOf(a, b)), store.created)
        assertNull(store.updated)
        assertEquals(7L, state.savedRouteId)
        assertFalse(state.saving)
    }

    @Test
    fun saveNeedsAName() {
        model.add(a); model.add(b)
        model.save()
        assertNull(store.created)
        assertEquals("Donne un nom à ton parcours pour l’enregistrer.", state.saveError)
        model.setName("x")
        assertNull(state.saveError)
    }

    @Test
    fun saveNeedsTwoWaypoints() {
        model.add(a)
        model.setName("x")
        assertFalse(state.canSave)
        model.save()
        assertNull(store.created)
    }

    @Test
    fun aFailedSaveKeepsTheEditAndShowsTheMessage() {
        store.saveResult = SaveResult.Failure("routing_failed", "Le routage a échoué.")
        model.add(a); model.add(b)
        model.setName("x")
        model.save()
        assertEquals("Le routage a échoué.", state.saveError)
        assertNull(state.savedRouteId)
        assertEquals(listOf(a, b), state.waypoints)
        assertTrue(state.canSave)
    }

    @Test
    fun importReplacesTheWaypointsAsOneUndoStep() {
        model.add(a); model.add(b)
        store.importResult = ImportResult.Imported(listOf(a, b, c, Coord(4.0, 50.0)), "Boucle planifiée")
        model.importGpx("sortie.gpx", ByteArray(10))
        assertEquals("sortie.gpx" to 10, store.imported)
        assertEquals(4, state.waypoints.size)
        assertEquals("Boucle planifiée", state.name)
        assertTrue(state.pendingFit)

        model.undo()
        assertEquals(listOf(a, b), state.waypoints)
        model.undo()
        assertEquals(listOf(a), state.waypoints)
    }

    @Test
    fun importKeepsANameTheRiderTyped() {
        model.setName("Mon nom")
        store.importResult = ImportResult.Imported(listOf(a, b), "Nom du GPX")
        model.importGpx("a.gpx", ByteArray(1))
        assertEquals("Mon nom", state.name)
    }

    @Test
    fun aRejectedImportLeavesTheWaypointsAndShowsTheMessage() {
        model.add(a); model.add(b)
        store.importResult = ImportResult.Failure("gpx_no_points", "Ce fichier GPX ne contient pas de tracé.")
        model.importGpx("a.gpx", ByteArray(1))
        assertEquals("Ce fichier GPX ne contient pas de tracé.", state.importError)
        assertEquals(listOf(a, b), state.waypoints)
        assertFalse(state.importing)
        model.dismissImportError()
        assertNull(state.importError)
    }

    private val stored = StoredRoute(
        id = 5, name = "Boucle Vincennes", sport = "run",
        waypoints = listOf(a, b), coordinates = listOf(a, c, b),
        distanceMeters = 12500.0, elevationGainMeters = 75.0, elevationSamples = listOf(0.0 to 35.0, 12500.0 to 40.0),
    )

    @Test
    fun editOpensTheStoredGeometryWithoutAPreviewCall() {
        store.loadResult = LoadResult.Loaded(stored)
        model.open(5)
        assertEquals(listOf(a, b), state.waypoints)
        assertEquals(listOf(a, c, b), state.route)
        assertEquals(12500.0, state.distanceMeters)
        assertEquals("Boucle Vincennes", state.name)
        assertEquals("run", state.sport)
        assertEquals(PreviewStatus.Ok, state.status)
        assertFalse(state.canUndo)
        assertTrue(state.pendingFit)
        assertTrue(preview.calls.isEmpty())
    }

    @Test
    fun theFirstChangeAfterOpeningRequestsAPreview() {
        store.loadResult = LoadResult.Loaded(stored)
        model.open(5)
        model.add(c)
        assertEquals(listOf(listOf(a, b, c)), preview.calls.toList())
        assertTrue(state.canUndo)
    }

    @Test
    fun savingAnOpenedRouteUpdatesIt() {
        store.loadResult = LoadResult.Loaded(stored)
        model.open(5)
        model.move(1, c)
        model.save()
        assertEquals(5L to RouteDraft("Boucle Vincennes", "run", listOf(a, c)), store.updated)
        assertNull(store.created)
        assertEquals(7L, state.savedRouteId)
    }

    @Test
    fun aNewRouteDoesNotOfferSavingAsANewOne() {
        model.add(a); model.add(b)
        model.setName("Boucle")
        assertFalse(state.offersSaveAsNew)
        model.saveAsNew()
        assertNull(store.copied)
        assertNull(state.savedRouteId)
    }

    @Test
    fun savingAsNewCopiesTheCurrentEditsAndShowsTheNewRoute() {
        store.loadResult = LoadResult.Loaded(stored)
        store.saveResult = SaveResult.Saved(31)
        model.open(5)
        assertTrue(state.offersSaveAsNew)
        model.move(1, c)
        model.sport = "trail_run"
        model.setName(" Boucle bis ")
        model.saveAsNew()
        assertEquals(5L to RouteDraft("Boucle bis", "trail_run", listOf(a, c)), store.copied)
        assertNull(store.updated)
        assertEquals(31L, state.savedRouteId)
        assertFalse(state.saving)
    }

    @Test
    fun aFailedSaveAsNewShowsTheMessage() {
        store.loadResult = LoadResult.Loaded(stored)
        store.saveResult = SaveResult.Failure("routing_failed", "Le routage a échoué.")
        model.open(5)
        model.saveAsNew()
        assertEquals("Le routage a échoué.", state.saveError)
        assertNull(state.savedRouteId)
        assertEquals(5L, state.routeId)
    }

    @Test
    fun aRouteThatCannotBeOpenedShowsTheMessage() {
        model.open(9)
        assertEquals("Introuvable.", state.saveError)
        assertFalse(state.loading)
    }
}
