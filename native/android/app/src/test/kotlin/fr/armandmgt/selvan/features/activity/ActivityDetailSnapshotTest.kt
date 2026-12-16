package fr.armandmgt.selvan.features.activity

import android.app.Application
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.material3.Text
import androidx.compose.ui.Alignment
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.onRoot
import com.github.takahirom.roborazzi.captureRoboImage
import fr.armandmgt.selvan.ui.theme.SelvanTheme
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/**
 * Snapshots of the detail screen with the map swapped for a placeholder (real
 * map pixels exist only on an emulator). Re-record with
 * `./gradlew :app:testDebugUnitTest -Proborazzi.record`.
 */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [35], application = Application::class, qualifiers = "w411dp-h1100dp-xxhdpi")
class ActivityDetailSnapshotTest {
    @get:Rule
    val composeRule = createComposeRule()

    private val placeholder: MapSlot = { _, modifier ->
        Box(modifier.background(Color(0xFFCFE3F3)), contentAlignment = Alignment.Center) { Text("Carte") }
    }

    private fun show(document: ActivityDocument, streams: ActivityStreams = Golden.streams()) {
        val model = ActivityDetailModel.from(document, streams)
        composeRule.setContent {
            SelvanTheme {
                ActivityDetailScreen(ActivityDetailState.Loaded(model), placeholder, onGearClick = {}, onRetry = {})
            }
        }
    }

    @Test
    fun `full activity`() {
        show(Golden.show())
        composeRule.onNodeWithText("Sortie 9001").assertIsDisplayed()
        composeRule.onNodeWithText("SAMEDI 10 JANVIER 2026 · PARIS").assertIsDisplayed()
        composeRule.onNodeWithTag(GEAR_TEST_TAG).assertIsDisplayed()
        composeRule.onNodeWithText("Super sortie").assertIsDisplayed()
        composeRule.onNodeWithTag(MAP_TEST_TAG).assertIsDisplayed()
        composeRule.onNodeWithTag(ELEVATION_TEST_TAG).assertIsDisplayed()
        composeRule.onRoot().captureRoboImage("src/test/snapshots/activity_detail_full.png")
    }

    @Test
    fun `no GPS shows no map`() {
        show(Golden.showNoGps())
        composeRule.onNodeWithTag(MAP_TEST_TAG).assertDoesNotExist()
        composeRule.onNodeWithTag(ELEVATION_TEST_TAG).assertIsDisplayed()
        composeRule.onNodeWithTag(GEAR_TEST_TAG).assertDoesNotExist()
        composeRule.onRoot().captureRoboImage("src/test/snapshots/activity_detail_no_gps.png")
    }

    @Test
    fun `no sensors shows no sensor metrics and no elevation chart`() {
        val streams = Golden.streams().let { it.copy(altitude = List(it.elapsedS.size) { null }) }
        show(Golden.showNoSensors(), streams)
        composeRule.onNodeWithTag(MAP_TEST_TAG).assertIsDisplayed()
        composeRule.onNodeWithTag(ELEVATION_TEST_TAG).assertDoesNotExist()
        composeRule.onNodeWithText("FC moyenne").assertDoesNotExist()
        composeRule.onRoot().captureRoboImage("src/test/snapshots/activity_detail_no_sensors.png")
    }
}
