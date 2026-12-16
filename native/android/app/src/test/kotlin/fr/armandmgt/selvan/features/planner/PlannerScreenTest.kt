package fr.armandmgt.selvan.features.planner

import android.app.Application
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertIsEnabled
import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.test.swipe
import fr.armandmgt.selvan.ui.theme.SelvanTheme
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

/** The planner screen over a placeholder map and a fake projection (the map slot seam). */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [35], application = Application::class, qualifiers = "w411dp-h800dp-mdpi")
class PlannerScreenTest {
    @get:Rule
    val composeRule = createComposeRule()

    private val scope = CoroutineScope(Dispatchers.Unconfined)
    private val projection = FakeProjection()

    // mdpi: 1 dp = 1 px. The fake projection puts lng 0.1 at x = 100 px, lat 49.9 at y = 100 px.
    private val a = Coord(0.1, 49.9)
    private val b = Coord(0.3, 49.7)

    private fun model() = PlannerModel(scope, { _, _ -> PreviewResult.Failure("none", "none") }, debounceMs = 0)

    private fun show(model: PlannerModel) = composeRule.setContent {
        SelvanTheme {
            PlannerScreen(model = model, projection = projection, cameraTick = { 0 }, onClose = {}) { _, _, _ ->
                Box(Modifier.fillMaxSize().testTag("planner-map"))
            }
        }
    }

    @Test
    fun handlesCarryTheirNumberAsIdAndTheEmptyHintShowsUntilTheFirstPoint() {
        val model = model()
        show(model)
        composeRule.onNodeWithText("Appui long sur la carte pour placer le départ").assertIsDisplayed()
        composeRule.runOnIdle { model.add(a); model.add(b) }
        composeRule.onNodeWithTag("planner-waypoint-1").assertIsDisplayed()
        composeRule.onNodeWithTag("planner-waypoint-2").assertIsDisplayed()
        composeRule.onNodeWithTag("planner-waypoint-3").assertDoesNotExist()
        composeRule.onNodeWithText("Appui long sur la carte pour placer le départ").assertDoesNotExist()
    }

    @Test
    fun tappingAHandleSelectsItAndOffersDeletion() {
        val model = model()
        show(model)
        composeRule.runOnIdle { model.add(a); model.add(b) }
        composeRule.onNodeWithTag("planner-waypoint-2").performClick()
        composeRule.onNodeWithText("Supprimer le point 2").assertIsDisplayed()
        composeRule.onNodeWithTag("planner-state").assertIsDisplayed()

        composeRule.onNodeWithTag("planner-delete-selected").performClick()
        composeRule.runOnIdle { assertEquals(listOf(a), model.state.value.waypoints) }
        composeRule.onNodeWithText("Supprimer le point 2").assertDoesNotExist()
    }

    @Test
    fun draggingAHandleMovesItOnReleaseInOneStep() {
        val model = model()
        show(model)
        composeRule.runOnIdle { model.add(a); model.add(b) }
        // Drag handle 2 100 px right and 50 px down.
        composeRule.onNodeWithTag("planner-waypoint-2").performTouchInput {
            swipe(center, Offset(center.x + 100f, center.y + 50f), durationMillis = 200)
        }
        composeRule.runOnIdle {
            val moved = model.state.value.waypoints[1]
            // The touch slop eats the first few pixels, so assert the direction, not the distance.
            assertTrue("moved right: ${moved.lng}", moved.lng in 0.35..0.42)
            assertTrue("moved down: ${moved.lat}", moved.lat in 49.62..49.69)
            assertEquals("déplacement #2", model.state.value.lastAction)
        }
    }

    @Test
    fun undoRedoAndClearAreEnabledFromTheModelState() {
        val model = model()
        show(model)
        composeRule.onNodeWithTag("planner-undo").assertIsNotEnabled()
        composeRule.onNodeWithTag("planner-clear").assertIsNotEnabled()
        composeRule.runOnIdle { model.add(a) }
        composeRule.onNodeWithTag("planner-undo").assertIsEnabled().performClick()
        composeRule.onNodeWithTag("planner-redo").assertIsEnabled()
        composeRule.runOnIdle { assertEquals(emptyList<Coord>(), model.state.value.waypoints) }
    }

    private class OpenedRouteStore(private val route: StoredRoute) : RouteStore {
        var copied: Pair<Long, RouteDraft>? = null
        override suspend fun create(draft: RouteDraft) = SaveResult.Saved(1)
        override suspend fun update(id: Long, draft: RouteDraft) = SaveResult.Saved(id)
        override suspend fun copy(id: Long, draft: RouteDraft): SaveResult {
            copied = id to draft
            return SaveResult.Saved(31)
        }
        override suspend fun load(id: Long) = LoadResult.Loaded(route)
        override suspend fun importGpx(filename: String, bytes: ByteArray) = ImportResult.Failure("none", "none")
    }

    @Test
    fun aNewRouteHasNoOverflowMenu() {
        show(model())
        composeRule.onNodeWithTag("planner-clear").assertIsDisplayed()
        composeRule.onNodeWithTag("planner-more").assertDoesNotExist()
    }

    @Test
    fun anOpenedRouteOffersSavingAsANewOneInTheOverflowMenu() {
        val store = OpenedRouteStore(
            StoredRoute(5, "Boucle", "bike", listOf(a, b), listOf(a, b), 1000.0, 10.0, emptyList()),
        )
        val model = PlannerModel(scope, { _, _ -> PreviewResult.Failure("none", "none") }, store = store, debounceMs = 0)
        model.open(5)
        show(model)

        composeRule.onNodeWithTag("planner-save-as-new").assertDoesNotExist()
        composeRule.onNodeWithTag("planner-more").performClick()
        composeRule.onNodeWithText("Enregistrer comme nouvel itinéraire").performClick()

        composeRule.runOnIdle {
            assertEquals(5L to RouteDraft("Boucle", "bike", listOf(a, b)), store.copied)
            assertEquals(31L, model.state.value.savedRouteId)
        }
    }
}
