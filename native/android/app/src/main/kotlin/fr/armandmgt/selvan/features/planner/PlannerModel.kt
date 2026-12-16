package fr.armandmgt.selvan.features.planner

import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlin.math.hypot

const val DEFAULT_SPORT = "bike"

/** A geographic position, in the planner's `[lng, lat]` order. */
data class Coord(val lng: Double, val lat: Double)

/** A position in the map view's pixel space. */
data class ScreenPoint(val x: Float, val y: Float)

/**
 * The projection seam: the only thing the planner needs from a map. MapLibre
 * implements it for real, tests pass a fake. Both directions return null while
 * the map isn't ready.
 */
interface Projection {
    fun toScreen(coord: Coord): ScreenPoint?
    fun toCoord(point: ScreenPoint): Coord?
}

/** A waypoint being dragged: the rubber band runs from its neighbours to [coordinate]. */
data class DragPreview(val movingIndex: Int, val coordinate: Coord)

/** The route the server computed for the current waypoints. */
data class PreviewRoute(
    val coordinates: List<Coord>,
    val distanceMeters: Double,
    val elevationGainMeters: Double,
    /** `[distance along the route in metres, elevation in metres]` pairs. */
    val elevationSamples: List<Pair<Double, Double>>,
)

sealed interface PreviewResult {
    data class Success(val route: PreviewRoute) : PreviewResult

    /** [code] is the envelope code (`no_route`, `routing_failed`, …); [message] is ready-to-show French. */
    data class Failure(val code: String, val message: String) : PreviewResult
}

/** Where the planner gets a route for its waypoints. */
fun interface PreviewSource {
    suspend fun preview(sport: String, waypoints: List<Coord>): PreviewResult
}

/** What a save sends. */
data class RouteDraft(val name: String, val sport: String, val waypoints: List<Coord>)

/** A stored route as `GET /planned_routes/:id.json` returns it for the editor. */
data class StoredRoute(
    val id: Long,
    val name: String,
    val sport: String,
    val waypoints: List<Coord>,
    val coordinates: List<Coord>,
    val distanceMeters: Double,
    val elevationGainMeters: Double,
    val elevationSamples: List<Pair<Double, Double>>,
)

sealed interface SaveResult {
    data class Saved(val id: Long) : SaveResult
    data class Failure(val code: String, val message: String) : SaveResult
}

sealed interface LoadResult {
    data class Loaded(val route: StoredRoute) : LoadResult
    data class Failure(val code: String, val message: String) : LoadResult
}

sealed interface ImportResult {
    /** The simplified track as waypoints, and the GPX's track name when it has one. */
    data class Imported(val waypoints: List<Coord>, val name: String?) : ImportResult
    data class Failure(val code: String, val message: String) : ImportResult
}

/** Where the planner saves, loads and imports routes (the rest of `PlannedRoutesController`). */
interface RouteStore {
    suspend fun create(draft: RouteDraft): SaveResult
    suspend fun update(id: Long, draft: RouteDraft): SaveResult
    /** Saves [draft] as a new route copied from [id]; [id] keeps its last saved state. */
    suspend fun copy(id: Long, draft: RouteDraft): SaveResult
    suspend fun load(id: Long): LoadResult
    suspend fun importGpx(filename: String, bytes: ByteArray): ImportResult
}

enum class PreviewStatus { Idle, Routing, Ok, Failed }

data class PlannerState(
    val waypoints: List<Coord> = emptyList(),
    val route: List<Coord> = emptyList(),
    val selectedIndex: Int? = null,
    val drag: DragPreview? = null,
    val canUndo: Boolean = false,
    val canRedo: Boolean = false,
    val distanceMeters: Double? = null,
    val elevationGainMeters: Double? = null,
    val elevationSamples: List<Pair<Double, Double>> = emptyList(),
    val status: PreviewStatus = PreviewStatus.Idle,
    /** The envelope's French `message` when the last preview failed. */
    val error: String? = null,
    val lastAction: String = "—",
    /** How many previews have completed; lets a text assertion wait for the next one. */
    val previewCount: Int = 0,
    /** Set by a GPX import (or by opening a stored route) so the map frames the route once, then cleared. */
    val pendingFit: Boolean = false,
    val name: String = "",
    val sport: String = DEFAULT_SPORT,
    /** The stored route being edited; null while creating. A save is a `PATCH` when set. */
    val routeId: Long? = null,
    /** True while a stored route is being fetched for editing. */
    val loading: Boolean = false,
    val saving: Boolean = false,
    val saveError: String? = null,
    /** Set once a save succeeded: the id of the route to show. */
    val savedRouteId: Long? = null,
    val importing: Boolean = false,
    val importError: String? = null,
) {
    /** What Enregistrer needs: a routable line, and nothing already in flight. */
    val canSave: Boolean get() = waypoints.size >= 2 && !saving && !loading

    /** Only an opened route can be kept while its edits become a new one. */
    val offersSaveAsNew: Boolean get() = routeId != null


    /**
     * One line of state for Maestro to assert on (the map and the handles
     * aren't text): `3 points · tracé 120 · sélection #2 · ajout #3 · ok #4`.
     */
    val summary: String
        get() {
            val routing = when (status) {
                PreviewStatus.Routing -> "routage…"
                PreviewStatus.Failed -> "erreur #$previewCount"
                else -> "ok #$previewCount"
            }
            val selection = selectedIndex?.let { "#${it + 1}" } ?: "—"
            return "${waypoints.size} points · tracé ${route.size} · sélection $selection · $lastAction · $routing"
        }

    /** The dashed line shown while a handle is dragged: its neighbours joined to the finger. */
    val rubberBand: List<Coord>
        get() {
            val d = drag ?: return emptyList()
            return listOfNotNull(waypoints.getOrNull(d.movingIndex - 1), d.coordinate, waypoints.getOrNull(d.movingIndex + 1))
        }
}

/**
 * The planner's editing core, ported from `route_planner_controller.js`: the
 * waypoint list, one undo/redo history for every edit, selection, the drag
 * rubber band, and a debounced route preview that refetches after each change.
 *
 * Gesture decisions ([longPress], [tap]) live here, not in the view, and see
 * the map only through a [Projection].
 */
class PlannerModel(
    private val scope: CoroutineScope,
    private val source: PreviewSource,
    sport: String = DEFAULT_SPORT,
    private val debounceMs: Long = PREVIEW_DEBOUNCE_MS,
    private val store: RouteStore? = null,
) {
    private val _state = MutableStateFlow(PlannerState(sport = sport))
    val state: StateFlow<PlannerState> = _state.asStateFlow()

    /** The sport sent with every preview and save; changing it re-routes. */
    var sport: String
        get() = state.value.sport
        set(value) {
            if (value == state.value.sport) return
            modify { copy(sport = value) }
            schedulePreview()
        }

    private val history = ArrayDeque<List<Coord>>()
    private val future = ArrayDeque<List<Coord>>()
    private var previewJob: Job? = null

    private val waypoints get() = state.value.waypoints

    // --- edits (each one lands in the history) ---

    fun add(coord: Coord) = edit(waypoints + coord, "ajout #${waypoints.size + 1}")

    fun move(index: Int, coord: Coord) {
        if (index !in waypoints.indices) return
        edit(waypoints.toMutableList().also { it[index] = coord }, "déplacement #${index + 1}", keepSelection = true)
    }

    /** Inserts at [index] (0..size); the new point becomes waypoint number `index + 1`. */
    fun insert(index: Int, coord: Coord) {
        val at = index.coerceIn(0, waypoints.size)
        edit(waypoints.toMutableList().also { it.add(at, coord) }, "insertion #${at + 1}")
    }

    fun remove(index: Int) {
        if (index !in waypoints.indices) return
        edit(waypoints.toMutableList().also { it.removeAt(index) }, "suppression #${index + 1}")
    }

    fun clear() = edit(emptyList(), "effacer")

    /** A GPX import replaces hand-placed waypoints, so undo has to bring them back. */
    fun importWaypoints(imported: List<Coord>) {
        if (imported == waypoints) return
        edit(imported, "import GPX (${imported.size} points)")
        modify { copy(pendingFit = imported.size >= 2) }
    }

    fun setName(name: String) = modify { copy(name = name, saveError = null) }

    // --- edit, import and save ---

    /**
     * Opens a stored route for editing from `GET /planned_routes/:id.json`. The
     * stored geometry is shown as is: no preview is requested until the first
     * change, and the opening isn't an undo step.
     */
    fun open(id: Long) {
        val store = store ?: return
        modify { copy(routeId = id, loading = true, saveError = null) }
        scope.launch {
            when (val result = store.load(id)) {
                is LoadResult.Loaded -> {
                    val r = result.route
                    history.clear()
                    future.clear()
                    modify {
                        copy(
                            waypoints = r.waypoints,
                            route = r.coordinates,
                            distanceMeters = r.distanceMeters,
                            elevationGainMeters = r.elevationGainMeters,
                            elevationSamples = r.elevationSamples,
                            name = r.name,
                            sport = r.sport,
                            status = PreviewStatus.Ok,
                            error = null,
                            loading = false,
                            canUndo = false,
                            canRedo = false,
                            selectedIndex = null,
                            lastAction = "ouverture",
                            pendingFit = r.waypoints.size >= 2,
                        )
                    }
                }
                is LoadResult.Failure -> modify { copy(loading = false, saveError = result.message) }
            }
        }
    }

    /**
     * Posts the route (`PATCH` when editing). The server routes it again on its
     * own, so the body is just the name, the sport and the waypoints. On success
     * [PlannerState.savedRouteId] is set for the screen to navigate on.
     */
    fun save() {
        val store = store ?: return
        val id = state.value.routeId
        persist { draft -> if (id != null) store.update(id, draft) else store.create(draft) }
    }

    /**
     * Enregistrer comme nouvel itinéraire: the current edits become a new route
     * through the opened route's copy, which stays as it was saved. On success
     * [PlannerState.savedRouteId] is the new route.
     */
    fun saveAsNew() {
        val store = store ?: return
        val id = state.value.routeId ?: return
        persist { draft -> store.copy(id, draft) }
    }

    private fun persist(send: suspend (RouteDraft) -> SaveResult) {
        val s = state.value
        if (!s.canSave) return
        if (s.name.isBlank()) {
            modify { copy(saveError = "Donne un nom à ton parcours pour l’enregistrer.") }
            return
        }
        val draft = RouteDraft(s.name.trim(), s.sport, s.waypoints)
        modify { copy(saving = true, saveError = null) }
        scope.launch {
            val result = send(draft)
            modify {
                when (result) {
                    is SaveResult.Saved -> copy(saving = false, savedRouteId = result.id)
                    is SaveResult.Failure -> copy(saving = false, saveError = result.message)
                }
            }
        }
    }

    /**
     * Sends a GPX file to `import_gpx` and swaps the waypoints for the simplified
     * track it returns, as one undoable step (the preview then re-routes them).
     * The route's name is filled in only if the rider hasn't typed one.
     */
    fun importGpx(filename: String, bytes: ByteArray) {
        val store = store ?: return
        if (state.value.importing) return
        modify { copy(importing = true, importError = null) }
        scope.launch {
            when (val result = store.importGpx(filename, bytes)) {
                is ImportResult.Imported -> {
                    importWaypoints(result.waypoints)
                    modify { copy(importing = false, name = name.ifBlank { result.name.orEmpty() }) }
                }
                is ImportResult.Failure -> modify { copy(importing = false, importError = result.message) }
            }
        }
    }

    /** For failures the screen finds before there's anything to send (unreadable or oversized file). */
    fun reportImportError(message: String) = modify { copy(importError = message) }

    fun dismissImportError() = modify { copy(importError = null) }

    fun dismissSaveError() = modify { copy(saveError = null) }

    fun undo() {
        val previous = history.removeLastOrNull() ?: return
        future.addLast(waypoints)
        apply(previous, "annuler")
    }

    fun redo() {
        val next = future.removeLastOrNull() ?: return
        history.addLast(waypoints)
        apply(next, "rétablir")
    }

    // --- selection and drag (never recorded) ---

    fun toggleSelection(index: Int) = modify {
        copy(selectedIndex = if (selectedIndex == index) null else index.takeIf { it in waypoints.indices })
    }

    fun deselect() = modify { copy(selectedIndex = null) }

    fun deleteSelected() {
        state.value.selectedIndex?.let(::remove)
    }

    /** Called on every drag frame; the waypoint itself doesn't move until [endDrag]. */
    fun dragTo(index: Int, coord: Coord) {
        if (index !in waypoints.indices) return
        modify { copy(drag = DragPreview(index, coord)) }
    }

    /** Commits the drag as one `move` (so one undo step) and refetches the preview. */
    fun endDrag() {
        val d = state.value.drag ?: return
        modify { copy(drag = null) }
        move(d.movingIndex, d.coordinate)
    }

    fun cancelDrag() = modify { copy(drag = null) }

    fun fitHandled() = modify { copy(pendingFit = false) }

    fun dismissError() = modify { copy(error = null) }

    /** Re-run the preview, e.g. after a routing failure. */
    fun retry() = schedulePreview()

    // --- gestures ---

    /**
     * Long-press on the map appends a waypoint, unless it landed on a handle
     * (the handle's own gestures win). Returns whether a waypoint was added,
     * which is when the caller gives its haptic.
     */
    fun longPress(point: ScreenPoint, projection: Projection, handleRadiusPx: Float): Boolean {
        if (nearHandle(point, projection, handleRadiusPx)) return false
        val coord = projection.toCoord(point) ?: return false
        add(coord)
        return true
    }

    /** A tap on the map: on the route line it inserts a waypoint there, anywhere else it deselects. */
    fun tap(point: ScreenPoint, projection: Projection, tolerancePx: Float) {
        val s = state.value
        val coord = projection.toCoord(point)
        if (coord != null && s.waypoints.size >= 2 && lineHit(point, s.route, projection, tolerancePx)) {
            insert(insertionIndex(coord), coord)
        } else {
            deselect()
        }
    }

    /** Which slot a point on the routed line belongs in; see the top-level [insertionIndex]. */
    fun insertionIndex(coord: Coord): Int = insertionIndex(coord, waypoints, state.value.route)

    private fun nearHandle(point: ScreenPoint, projection: Projection, radiusPx: Float) =
        waypoints.any { w -> projection.toScreen(w)?.let { hypot(it.x - point.x, it.y - point.y) <= radiusPx } == true }

    // --- internals ---

    private fun edit(next: List<Coord>, action: String, keepSelection: Boolean = false) {
        if (next == waypoints) return
        history.addLast(waypoints)
        if (history.size > HISTORY_LIMIT) history.removeFirst()
        future.clear()
        apply(next, action, keepSelection)
    }

    /** Indices shift on every change but a move, so only a move keeps the selection. */
    private fun apply(next: List<Coord>, action: String, keepSelection: Boolean = false) {
        modify {
            copy(
                waypoints = next,
                lastAction = action,
                canUndo = history.isNotEmpty(),
                canRedo = future.isNotEmpty(),
                selectedIndex = selectedIndex?.takeIf { keepSelection && it in next.indices },
                drag = null,
            )
        }
        schedulePreview()
    }

    private fun modify(block: PlannerState.() -> PlannerState) = _state.update { it.block() }

    private fun schedulePreview() {
        previewJob?.cancel()
        val points = waypoints
        if (points.size < 2) {
            modify {
                copy(route = emptyList(), distanceMeters = null, elevationGainMeters = null,
                    elevationSamples = emptyList(), status = PreviewStatus.Idle, error = null)
            }
            return
        }
        val sportNow = sport
        previewJob = scope.launch {
            delay(debounceMs)
            modify { copy(status = PreviewStatus.Routing) }
            val result = source.preview(sportNow, points)
            modify {
                when (result) {
                    is PreviewResult.Success -> copy(
                        route = result.route.coordinates,
                        distanceMeters = result.route.distanceMeters,
                        elevationGainMeters = result.route.elevationGainMeters,
                        elevationSamples = result.route.elevationSamples,
                        status = PreviewStatus.Ok,
                        error = null,
                        previewCount = previewCount + 1,
                    )
                    is PreviewResult.Failure -> copy(status = PreviewStatus.Failed, error = result.message, previewCount = previewCount + 1)
                }
            }
        }
    }

    companion object {
        const val PREVIEW_DEBOUNCE_MS = 200L
        const val HISTORY_LIMIT = 50

        /** Line hit-test tolerance, in dp (a 3 px web line is too thin to tap exactly). */
        const val LINE_TOLERANCE_DP = 18f

        /** The visible dot, and the touch area around it, in dp. */
        const val HANDLE_DOT_DP = 26f
        const val HANDLE_HIT_DP = 48f
    }
}

/**
 * Ported from the web: map each waypoint and the tapped point onto the routed
 * polyline by nearest index, then bracket the tap between two waypoints. With
 * no route yet it appends.
 */
fun insertionIndex(coord: Coord, waypoints: List<Coord>, route: List<Coord>): Int {
    if (route.size < 2 || waypoints.size < 2) return waypoints.size
    val hit = nearestIndex(coord, route)
    val indices = waypoints.map { nearestIndex(it, route) }
    for (i in 0 until indices.size - 1) {
        if (hit >= indices[i] && hit <= indices[i + 1]) return i + 1
    }
    return waypoints.size
}

private fun nearestIndex(c: Coord, route: List<Coord>): Int {
    var best = 0
    var bestDist = Double.MAX_VALUE
    for (i in route.indices) {
        val dx = route[i].lng - c.lng
        val dy = route[i].lat - c.lat
        val d = dx * dx + dy * dy
        if (d < bestDist) {
            bestDist = d
            best = i
        }
    }
    return best
}

/**
 * Whether [point] is within [tolerancePx] of the route polyline, measured in
 * screen space through [projection] (a distance in degrees would mean something
 * different at every zoom).
 */
fun lineHit(point: ScreenPoint, route: List<Coord>, projection: Projection, tolerancePx: Float): Boolean =
    distanceToLine(point, route, projection) <= tolerancePx

fun distanceToLine(point: ScreenPoint, route: List<Coord>, projection: Projection): Float {
    val pts = route.mapNotNull(projection::toScreen)
    var best = Float.MAX_VALUE
    for (i in 0 until pts.size - 1) {
        val a = pts[i]
        val b = pts[i + 1]
        val dx = b.x - a.x
        val dy = b.y - a.y
        val len2 = dx * dx + dy * dy
        val t = if (len2 == 0f) 0f else (((point.x - a.x) * dx + (point.y - a.y) * dy) / len2).coerceIn(0f, 1f)
        best = minOf(best, hypot(point.x - (a.x + t * dx), point.y - (a.y + t * dy)))
    }
    return best
}
