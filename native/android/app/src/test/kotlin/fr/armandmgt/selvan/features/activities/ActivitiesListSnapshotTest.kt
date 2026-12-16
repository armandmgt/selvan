package fr.armandmgt.selvan.features.activities

import android.app.Application
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onRoot
import com.github.takahirom.roborazzi.captureRoboImage
import fr.armandmgt.selvan.ui.theme.SelvanTheme
import kotlinx.coroutines.flow.emptyFlow
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/**
 * Snapshots of the list's rows, empty and error states, verified against
 * `src/test/snapshots/activities_*.png`; re-record with
 * `./gradlew :app:testDebugUnitTest -Proborazzi.record`.
 */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [35], application = Application::class, qualifiers = "w411dp-h500dp-xxhdpi")
class ActivitiesListSnapshotTest {
    @get:Rule
    val composeRule = createComposeRule()

    private val rows = listOf(
        ActivitySummary(1, "Sortie du matin", "bike", "2026-01-10T09:00:00+01:00", "Paris", 42500.5, 6600, 320.0),
        ActivitySummary(2, "Footing", "run", "2026-01-08T18:30:00+01:00", "Lyon", 9800.0, 2700, null),
        ActivitySummary(3, "Séance de natation", "swim", "2026-01-05T07:00:00+01:00", null, null, 1800, null),
    )

    private fun show(state: ActivitiesListState) {
        composeRule.setContent {
            SelvanTheme {
                ActivitiesListContent(
                    state = state,
                    scrollToTop = emptyFlow(),
                    onRefresh = {},
                    onRetry = {},
                    onLoadMore = {},
                    onRowClick = {},
                )
            }
        }
    }

    @Test
    fun rows() {
        show(ActivitiesListState(phase = ListPhase.Content, items = rows))

        composeRule.onNodeWithTag("activity_row_1").assertExists()
        composeRule.onRoot().captureRoboImage("src/test/snapshots/activities_rows.png")
    }

    @Test
    fun empty() {
        show(ActivitiesListState(phase = ListPhase.Empty))

        composeRule.onNodeWithTag("activities_empty").assertExists()
        composeRule.onRoot().captureRoboImage("src/test/snapshots/activities_empty.png")
    }

    @Test
    fun error() {
        show(ActivitiesListState(phase = ListPhase.Error))

        composeRule.onNodeWithTag("activities_error").assertExists()
        composeRule.onRoot().captureRoboImage("src/test/snapshots/activities_error.png")
    }
}
