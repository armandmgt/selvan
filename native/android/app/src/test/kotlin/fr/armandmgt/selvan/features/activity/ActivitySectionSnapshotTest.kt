package fr.armandmgt.selvan.features.activity

import android.app.Application
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.padding
import androidx.compose.ui.Modifier
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onNodeWithTag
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

/** Snapshots of the metric chart (Vico), effort and zones, plus the router pushes. */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [35], application = Application::class, qualifiers = "w411dp-h900dp-xxhdpi")
class ActivitySectionSnapshotTest {
    @get:Rule
    val composeRule = createComposeRule()

    private val pushes = mutableListOf<String>()
    private val router = ActivityRouter { pushes += it }

    private fun chart(metric: ChartMetric, name: String) {
        val charts = MetricCharts.from(Golden.streams())!!
        composeRule.setContent {
            SelvanTheme { Column(Modifier.padding(16.dp)) { MetricChartSection(charts, onScrub = {}, initial = metric) } }
        }
        composeRule.waitForIdle()
        composeRule.onNodeWithTag(METRIC_CHART_TEST_TAG).assertIsDisplayed()
        composeRule.onNodeWithTag("activity-metric-chart").captureRoboImage("src/test/snapshots/$name.png")
    }

    @Test fun `speed chart`() = chart(ChartMetric.Speed, "activity_chart_speed")

    @Test fun `cadence chart`() = chart(ChartMetric.Cadence, "activity_chart_cadence")

    @Test fun `power chart`() = chart(ChartMetric.Power, "activity_chart_power")

    @Test fun `heart rate chart`() = chart(ChartMetric.HeartRate, "activity_chart_heart_rate")

    @Test
    fun `picker switches the series`() {
        val charts = MetricCharts.from(Golden.streams())!!
        composeRule.setContent { SelvanTheme { MetricChartSection(charts, onScrub = {}) } }
        composeRule.onNodeWithTag(metricOptionTag(ChartMetric.Power)).performClick()
        composeRule.waitForIdle()
        composeRule.onNodeWithTag(METRIC_CHART_TEST_TAG).assertIsDisplayed()
    }

    @Test
    fun `effort and zones`() {
        val model = ActivityDetailModel.from(Golden.show(), Golden.streams())
        composeRule.setContent {
            SelvanTheme {
                Column(Modifier.padding(16.dp)) {
                    EffortScoreRow(model.effort!!, router)
                    ZoneSectionView(model.zones.heartRate!!, HR_ZONES_TEST_TAG)
                    ZoneSectionView(model.zones.power!!, POWER_ZONES_TEST_TAG)
                }
            }
        }
        composeRule.onNodeWithTag(EFFORT_TEST_TAG).assertIsDisplayed()
        composeRule.onNodeWithTag(HR_ZONES_TEST_TAG).assertIsDisplayed()
        composeRule.onNodeWithTag(POWER_ZONES_TEST_TAG).assertIsDisplayed()
        composeRule.onNodeWithTag(EFFORT_TEST_TAG).captureRoboImage("src/test/snapshots/activity_effort.png")
        composeRule.onNodeWithTag(HR_ZONES_TEST_TAG).captureRoboImage("src/test/snapshots/activity_zones_hr.png")
        composeRule.onNodeWithTag(POWER_ZONES_TEST_TAG).captureRoboImage("src/test/snapshots/activity_zones_power.png")
    }

    @Test
    fun `effort pushes forme and hints push the settings page`() {
        val model = ActivityDetailModel.from(Golden.show(), Golden.streams())
        val hints = ZonesModel.from(Golden.showNoGps())
        composeRule.setContent {
            SelvanTheme {
                Column {
                    EffortScoreRow(model.effort!!, router)
                    ZoneHintView(hints.powerHint!!, router, POWER_HINT_TEST_TAG)
                }
            }
        }
        composeRule.onNodeWithTag(POWER_HINT_TEST_TAG).performClick()
        composeRule.onNodeWithTag(EFFORT_LINK_TEST_TAG).performClick()
        assertEquals(listOf("/user", "/forme"), pushes)
    }
}
