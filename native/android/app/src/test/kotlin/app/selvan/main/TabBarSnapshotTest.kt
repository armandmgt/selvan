package app.selvan.main

import android.app.Application
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.assertCountEquals
import androidx.compose.ui.test.assertIsSelected
import androidx.compose.ui.test.onAllNodesWithContentDescription
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.onRoot
import com.github.takahirom.roborazzi.captureRoboImage
import app.selvan.ui.theme.SelvanTheme
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/**
 * Snapshot of the tab bar with the Activités tab selected: the selection pill
 * must be the app's accent, not Material's default green. Verified against
 * `src/test/snapshots/tab_bar_selected.png`; re-record with
 * `./gradlew :app:testDebugUnitTest -Proborazzi.record`.
 */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [35], application = Application::class, qualifiers = "w411dp-h200dp-xxhdpi")
class TabBarSnapshotTest {
    @get:Rule
    val composeRule = createComposeRule()

    @Test
    fun `tab bar with Activités selected`() {
        composeRule.setContent {
            SelvanTheme {
                TabBar(
                    state = TabBarState(selectedTab = TabBarState.ACTIVITIES_TAB),
                    tabs = mainTabs,
                    onTabSelected = {},
                    onTabReselected = {},
                )
            }
        }

        composeRule.onNodeWithText("Activités").assertIsSelected()
        composeRule.onRoot().captureRoboImage("src/test/snapshots/tab_bar_selected.png")
    }

    @Test
    fun `the badge count is announced on the Tableau de bord tab only`() {
        composeRule.setContent {
            SelvanTheme {
                TabBar(TabBarState(dashboardBadge = 2), mainTabs, onTabSelected = {}, onTabReselected = {})
            }
        }

        composeRule.onNodeWithContentDescription("Tableau de bord, 2 notifications").assertIsSelected()
        composeRule.onAllNodesWithContentDescription("notification", substring = true).assertCountEquals(1)
    }
}
