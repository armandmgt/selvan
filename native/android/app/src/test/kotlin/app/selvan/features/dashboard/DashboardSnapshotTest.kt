package app.selvan.features.dashboard

import android.app.Application
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.test.assertIsFocused
import androidx.compose.ui.test.assertIsNotFocused
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.test.performClick
import com.github.takahirom.roborazzi.captureRoboImage
import app.selvan.ui.theme.SelvanTheme
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/**
 * Full dashboard per period and for a user with no activities, drawn from the
 * server's golden files. Verified against `src/test/snapshots/dashboard_*.png`;
 * re-record with `./gradlew :app:testDebugUnitTest -Proborazzi.record`.
 */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [35], application = Application::class, qualifiers = "w411dp-h2400dp-xhdpi")
class DashboardSnapshotTest {
    @get:Rule
    val composeRule = createComposeRule()

    private fun snapshot(name: String, state: DashboardState, expectedText: String) {
        composeRule.setContent {
            SelvanTheme { DashboardScreen(state, DashboardActions(), greeting = "Armand") }
        }
        composeRule.onNodeWithText(expectedText).assertExists()
        composeRule.onRoot().captureRoboImage("src/test/snapshots/dashboard_$name.png")
    }

    private fun loaded(period: PeriodKey, fixture: String = "dashboard_show") =
        DashboardState(dashboard = Golden.dashboard(fixture), period = period)

    @Test
    fun `semaine`() = snapshot("week", loaded(PeriodKey.Week), "il y a 12 sem.")

    @Test
    fun `mois`() = snapshot("month", loaded(PeriodKey.Month), "il y a 12 mois")

    @Test
    fun `annee`() = snapshot("year", loaded(PeriodKey.Year), "2022")

    @Test
    fun `tout shows the personal records`() = snapshot("all", loaded(PeriodKey.All), "Records personnels".uppercase())

    @Test
    fun `empty user`() = snapshot("empty", loaded(PeriodKey.Week, "dashboard_show_empty"), "Aucune activité pour le moment.")

    @Test
    fun `sections are hidden when empty and records only show on Tout`() {
        composeRule.setContent {
            SelvanTheme { DashboardScreen(loaded(PeriodKey.Week, "dashboard_show_empty"), DashboardActions()) }
        }
        composeRule.onNodeWithText("Vos dernières sorties").assertDoesNotExist()
        composeRule.onNodeWithText("Entretien à prévoir").assertDoesNotExist()
        composeRule.onNodeWithText("RECORDS PERSONNELS").assertDoesNotExist()
        composeRule.onNodeWithText("Bonjour").assertExists()
    }

    @Test
    fun `records are not shown on Semaine`() {
        composeRule.setContent { SelvanTheme { DashboardScreen(loaded(PeriodKey.Week), DashboardActions()) } }
        composeRule.onNodeWithText("RECORDS PERSONNELS").assertDoesNotExist()
        composeRule.onNodeWithText("Vos dernières sorties").assertExists()
        composeRule.onNodeWithText("Entretien à prévoir").assertExists()
    }

    @Test
    fun `naming a row doesn't hand its focus to the next activity's field`() {
        val loaded = Golden.dashboard()
        val first = loaded.awaitingName.first()
        val next = first.copy(id = first.id + 1)
        var state by mutableStateOf(DashboardState(loaded.copy(awaitingName = listOf(first, next))))
        composeRule.setContent { SelvanTheme { DashboardScreen(state, DashboardActions()) } }
        composeRule.onNodeWithTag("dashboard_name_field_${first.id}").performClick().assertIsFocused()

        state = DashboardState(loaded.copy(awaitingName = listOf(next)))

        composeRule.onNodeWithTag("dashboard_name_field_${next.id}").assertIsNotFocused()
    }
}
