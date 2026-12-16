package fr.armandmgt.selvan.features.activity

import android.app.Application
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.padding
import androidx.compose.ui.Modifier
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.unit.dp
import com.github.takahirom.roborazzi.captureRoboImage
import fr.armandmgt.selvan.ui.theme.SelvanTheme
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/** Efforts sections, the nav bar's share button and the dialogs. Re-record with `-Proborazzi.record`. */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [35], application = Application::class, qualifiers = "w411dp-h900dp-xxhdpi")
class ActivityEffortsSnapshotTest {
    @get:Rule
    val composeRule = createComposeRule()

    private val pushes = mutableListOf<String>()
    private val requested = mutableListOf<EffortRow>()
    private val model = ActivityDetailModel.from(Golden.show(), Golden.streams())

    private val actions = object : ActivityDetailActions by ActivityDetailActions.None {
        override fun onEffortActionRequested(effort: EffortRow) {
            requested += effort
        }
    }

    @Test
    fun `efforts with a Retiré row`() {
        var selected: String? = null
        composeRule.setContent {
            SelvanTheme {
                Column(Modifier.padding(16.dp).testTag("root")) {
                    EffortsSections(model.efforts, model.id, selected, { selected = it.key }, { pushes += it }, actions)
                }
            }
        }
        composeRule.onNodeWithTag(BEST_EFFORTS_TEST_TAG).assertIsDisplayed()
        composeRule.onNodeWithTag("root").captureRoboImage("src/test/snapshots/activity_efforts.png")
    }

    @Test
    fun `leaderboard, create segment and Retirer route through the router and actions`() {
        composeRule.setContent {
            SelvanTheme {
                Column {
                    EffortsSections(model.efforts, model.id, null, {}, { pushes += it }, actions)
                }
            }
        }
        val segment = model.efforts.segments.single()
        composeRule.onNodeWithTag(leaderboardTag(segment)).performClick()
        composeRule.onNodeWithTag(CREATE_SEGMENT_TEST_TAG).performClick()
        assertEquals(listOf("/segments/9101", "/activities/9001/segments/new"), pushes)

        val removed = model.efforts.best[1]
        composeRule.onNodeWithTag(effortActionTag(model.efforts.best[0])).performClick()
        composeRule.onNodeWithTag(effortActionTag(removed)).performClick()
        assertEquals(listOf(model.efforts.best[0], removed), requested)
    }

    @Test
    fun `tapping an effort highlights its range on the map, tapping again clears it`() {
        var map: ActivityMapModel? = null
        composeRule.setContent {
            SelvanTheme {
                ActivityDetailScreen(
                    ActivityDetailState.Loaded(model),
                    mapSlot = { m, _ -> map = m },
                    onGearClick = {},
                    onRetry = {},
                )
            }
        }
        val first = model.efforts.best[0]
        composeRule.onNodeWithTag(effortTag(first)).performScrollTo().performClick()
        composeRule.waitForIdle()
        assertEquals(5..60, map!!.highlightedRange)
        composeRule.onNodeWithTag(effortTag(first)).performClick()
        composeRule.waitForIdle()
        assertNull(map!!.highlightedRange)
        // A power effort has no GPS range: nothing to highlight.
        composeRule.onNodeWithTag(effortTag(model.efforts.best[2])).performScrollTo().performClick()
        composeRule.waitForIdle()
        assertNull(map!!.highlightedRange)
    }

    private fun screen(model: ActivityDetailModel, actions: ActivityDetailActions = ActivityDetailActions.None) =
        composeRule.setContent {
            SelvanTheme {
                Column { DetailTopBar(model, actions) }
            }
        }

    @Test
    fun `share button shows on a shareable activity`() {
        screen(model)
        composeRule.onNodeWithTag(SHARE_TEST_TAG).assertIsDisplayed()
        composeRule.onNodeWithTag(MENU_TEST_TAG).assertIsDisplayed()
        composeRule.onRoot().captureRoboImage("src/test/snapshots/activity_nav_shareable.png")
    }

    @Test
    fun `share button is hidden on a private activity`() {
        val private = model.withVisibility(Visibility.Private, null)
        screen(private)
        composeRule.onNodeWithTag(SHARE_TEST_TAG).assertDoesNotExist()
        composeRule.onNodeWithTag(MENU_TEST_TAG).assertIsDisplayed()
        composeRule.onRoot().captureRoboImage("src/test/snapshots/activity_nav_private.png")
    }

    @Test
    fun `menu picks a visibility, Modifier and Supprimer`() {
        val calls = mutableListOf<String>()
        val recorder = object : ActivityDetailActions by ActivityDetailActions.None {
            override fun onVisibility(visibility: Visibility) {
                calls += "visibility ${visibility.wire}"
            }
            override fun onModify() {
                calls += "modify"
            }
            override fun onDeleteRequested() {
                calls += "delete"
            }
        }
        screen(model, recorder)
        for (tag in listOf(visibilityTag(Visibility.Public), MODIFY_TEST_TAG, DELETE_TEST_TAG)) {
            composeRule.onNodeWithTag(MENU_TEST_TAG).performClick()
            composeRule.onNodeWithTag(tag).performClick()
        }
        assertEquals(listOf("visibility public", "modify", "delete"), calls)
    }

    @Test
    fun `confirm dialog renders`() {
        composeRule.setContent {
            SelvanTheme {
                ActivityDetailScreen(
                    ActivityDetailState.Loaded(model),
                    mapSlot = { _, _ -> },
                    onGearClick = {},
                    onRetry = {},
                    confirmation = Confirmation.RemoveEffort(model.efforts.best[0]),
                )
            }
        }
        composeRule.onNodeWithTag(CONFIRM_TEST_TAG).assertIsDisplayed()
    }

    @Test
    fun `error dialog shows the envelope message`() {
        composeRule.setContent {
            SelvanTheme {
                ActivityDetailScreen(
                    ActivityDetailState.Loaded(model),
                    mapSlot = { _, _ -> },
                    onGearClick = {},
                    onRetry = {},
                    message = "Cet élément est introuvable.",
                )
            }
        }
        composeRule.onNodeWithTag(ERROR_TEST_TAG).assertIsDisplayed()
    }
}
