package fr.armandmgt.selvan.features.planner

import android.app.Application
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.material3.MaterialTheme
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertIsEnabled
import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.test.performClick
import androidx.compose.ui.unit.dp
import com.github.takahirom.roborazzi.captureRoboImage
import fr.armandmgt.selvan.ui.theme.SelvanTheme
import org.junit.Assert.assertEquals
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/**
 * Snapshots of the planner sheet's states, rendered without the scaffold (the
 * peek is the same content clipped to 130 dp). Re-record with
 * `./gradlew :app:testDebugUnitTest -Proborazzi.record`.
 */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [35], application = Application::class, qualifiers = "w411dp-h800dp-xxhdpi")
class PlannerSheetSnapshotTest {
    @get:Rule
    val composeRule = createComposeRule()

    private val a = Coord(2.35, 48.85)
    private val b = Coord(2.36, 48.86)

    private val routed = PlannerState(
        waypoints = listOf(a, b),
        route = listOf(a, b),
        distanceMeters = 12500.0,
        elevationGainMeters = 75.0,
        elevationSamples = listOf(0.0 to 35.0, 3000.0 to 52.0, 6000.0 to 60.0, 9000.0 to 48.0, 12500.0 to 40.0),
        status = PreviewStatus.Ok,
        name = "Boucle Vincennes",
    )

    private val saved = mutableListOf<String>()

    private fun show(state: PlannerState, peekOnly: Boolean = false) {
        composeRule.setContent {
            SelvanTheme {
                val clip = if (peekOnly) Modifier.height(PlannerSheetDefaults.PeekHeight).clipToBounds() else Modifier
                Box(Modifier.fillMaxWidth().background(MaterialTheme.colorScheme.surfaceContainerLow).then(clip)) {
                    PlannerSheetContent(
                        state = state,
                        onNameChange = {},
                        onSportChange = { saved += "sport:$it" },
                        onSave = { saved += "save" },
                        onImport = { saved += "import" },
                    )
                }
            }
        }
    }

    @Test
    fun `peek shows distance, D+ and Enregistrer`() {
        show(routed, peekOnly = true)
        composeRule.onNodeWithText("12,5 km").assertIsDisplayed()
        composeRule.onNodeWithText("75 m").assertIsDisplayed()
        composeRule.onNodeWithTag("planner-save").assertIsDisplayed().assertIsEnabled()
        composeRule.onRoot().captureRoboImage("src/test/snapshots/planner_sheet_peek.png")
    }

    @Test
    fun `expanded shows the name, sport, profile and the import button`() {
        show(routed)
        composeRule.onNodeWithText("Boucle Vincennes").assertIsDisplayed()
        composeRule.onNodeWithTag("planner-sport-bike").assertIsDisplayed()
        composeRule.onNodeWithTag("planner-profile").assertIsDisplayed()
        composeRule.onNodeWithText("Importer un GPX").assertIsDisplayed()
        composeRule.onRoot().captureRoboImage("src/test/snapshots/planner_sheet_expanded.png")
    }

    @Test
    fun `empty planner has nothing to save`() {
        show(PlannerState())
        composeRule.onNodeWithTag("planner-save").assertIsNotEnabled()
        composeRule.onRoot().captureRoboImage("src/test/snapshots/planner_sheet_empty.png")
    }

    @Test
    fun `save and import errors show under the buttons`() {
        show(routed.copy(saveError = "Donne un nom à ton parcours pour l’enregistrer.", importError = "Ce fichier GPX ne contient pas de tracé."))
        composeRule.onNodeWithTag("planner-save-error").assertIsDisplayed()
        composeRule.onNodeWithTag("planner-import-error").assertIsDisplayed()
        composeRule.onRoot().captureRoboImage("src/test/snapshots/planner_sheet_errors.png")
    }

    @Test
    fun `saving disables Enregistrer`() {
        show(routed.copy(saving = true), peekOnly = true)
        composeRule.onNodeWithText("Enregistrement…").assertIsNotEnabled()
        composeRule.onRoot().captureRoboImage("src/test/snapshots/planner_sheet_saving.png")
    }

    @Test
    fun `the buttons and chips call back`() {
        show(routed)
        composeRule.onNodeWithTag("planner-sport-gravel_ride").performClick()
        composeRule.onNodeWithTag("planner-import").performClick()
        composeRule.onNodeWithTag("planner-save").performClick()
        assertEquals(listOf("sport:gravel_ride", "import", "save"), saved)
    }
}
