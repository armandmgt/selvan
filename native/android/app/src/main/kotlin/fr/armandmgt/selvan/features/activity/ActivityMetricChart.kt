package fr.armandmgt.selvan.features.activity

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.FilterChip
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.unit.dp
import com.patrykandpatrick.vico.compose.cartesian.CartesianChartHost
import com.patrykandpatrick.vico.compose.cartesian.axis.HorizontalAxis
import com.patrykandpatrick.vico.compose.cartesian.axis.VerticalAxis
import com.patrykandpatrick.vico.compose.cartesian.data.CartesianChartModel
import com.patrykandpatrick.vico.compose.cartesian.data.LineCartesianLayerModel
import com.patrykandpatrick.vico.compose.cartesian.data.CartesianValueFormatter
import com.patrykandpatrick.vico.compose.cartesian.layer.LineCartesianLayer
import com.patrykandpatrick.vico.compose.cartesian.layer.rememberLine
import com.patrykandpatrick.vico.compose.cartesian.layer.rememberLineCartesianLayer
import com.patrykandpatrick.vico.compose.cartesian.marker.CartesianMarker
import com.patrykandpatrick.vico.compose.cartesian.marker.CartesianMarkerVisibilityListener
import com.patrykandpatrick.vico.compose.cartesian.marker.DefaultCartesianMarker
import com.patrykandpatrick.vico.compose.cartesian.marker.LineCartesianLayerMarkerTarget
import com.patrykandpatrick.vico.compose.cartesian.marker.rememberDefaultCartesianMarker
import com.patrykandpatrick.vico.compose.cartesian.rememberCartesianChart
import com.patrykandpatrick.vico.compose.common.Fill
import com.patrykandpatrick.vico.compose.common.component.rememberTextComponent

const val METRIC_CHART_TEST_TAG = "activity-metric-chart"

/** The `i`-th picker option's tag, so tests can tap "Puissance" without matching text twice. */
fun metricOptionTag(metric: ChartMetric) = "activity-metric-option-${metric.name}"

/**
 * One metric chart with a segmented picker (Vitesse / Cadence / Puissance / FC),
 * drawn with Vico. Options exist only for series that have data. Pressing and
 * dragging on the chart reports the stream index under the finger through
 * [onScrub] (null on release): the same index the elevation profile reports.
 */
@Composable
fun MetricChartSection(
    charts: MetricCharts,
    onScrub: (Int?) -> Unit,
    modifier: Modifier = Modifier,
    initial: ChartMetric = charts.series.first().metric,
) {
    var selected by remember(charts) { mutableStateOf(initial.takeIf { m -> charts.series.any { it.metric == m } } ?: charts.series.first().metric) }
    val series = charts.series.first { it.metric == selected }
    Column(modifier.padding(bottom = 16.dp)) {
        Row(Modifier.fillMaxWidth().padding(bottom = 8.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            charts.series.forEach { option ->
                FilterChip(
                    selected = option.metric == selected,
                    onClick = {
                        if (option.metric != selected) {
                            onScrub(null)
                            selected = option.metric
                        }
                    },
                    label = { Text(option.label) },
                    modifier = Modifier.testTag(metricOptionTag(option.metric)),
                )
            }
        }
        MetricChart(series, charts, onScrub)
    }
}

@Composable
private fun MetricChart(series: MetricSeries, charts: MetricCharts, onScrub: (Int?) -> Unit) {
    val accent = MaterialTheme.colorScheme.primary
    // A plain model, not a producer: the data is ready on the first frame (and in snapshots).
    val model = remember(series) {
        CartesianChartModel(LineCartesianLayerModel.build { series(series.indices, series.values) })
    }

    val markerLabel = rememberTextComponent(
        style = androidx.compose.ui.text.TextStyle(
            color = MaterialTheme.colorScheme.onSurface,
            fontSize = androidx.compose.ui.unit.TextUnit(12f, androidx.compose.ui.unit.TextUnitType.Sp),
        ),
    )
    val marker = rememberDefaultCartesianMarker(
        label = markerLabel,
        valueFormatter = remember(series, charts) {
            DefaultCartesianMarker.ValueFormatter { _, targets ->
                val target = targets.firstOrNull() as? LineCartesianLayerMarkerTarget
                val y = target?.points?.firstOrNull()?.entry?.y ?: return@ValueFormatter ""
                "${formatValue(series.metric, y)} · ${charts.elapsedLabel(target.x.toInt())}"
            }
        },
    )
    val listener = remember(onScrub) {
        object : CartesianMarkerVisibilityListener {
            override fun onShown(marker: CartesianMarker, targets: List<CartesianMarker.Target>) = scrub(targets)
            override fun onUpdated(marker: CartesianMarker, targets: List<CartesianMarker.Target>) = scrub(targets)
            override fun onHidden(marker: CartesianMarker) = onScrub(null)
            private fun scrub(targets: List<CartesianMarker.Target>) = onScrub(targets.firstOrNull()?.x?.toInt())
        }
    }

    val chart = rememberCartesianChart(
        rememberLineCartesianLayer(
            LineCartesianLayer.LineProvider.series(
                LineCartesianLayer.rememberLine(
                    fill = LineCartesianLayer.LineFill.single(Fill(accent)),
                    areaFill = LineCartesianLayer.AreaFill.single(
                        Fill(Brush.verticalGradient(listOf(accent.copy(alpha = 0.35f), Color.Transparent))),
                    ),
                ),
            ),
        ),
        startAxis = VerticalAxis.rememberStart(
            valueFormatter = remember(series) {
                CartesianValueFormatter { _, value, _ -> formatValue(series.metric, value) }
            },
        ),
        bottomAxis = HorizontalAxis.rememberBottom(
            valueFormatter = remember(charts) {
                CartesianValueFormatter { _, value, _ -> charts.elapsedLabel(value.toInt()) }
            },
        ),
        marker = marker,
        markerVisibilityListener = listener,
    )
    CartesianChartHost(
        chart = chart,
        model = model,
        modifier = Modifier.fillMaxWidth().height(180.dp).testTag(METRIC_CHART_TEST_TAG),
    )
}

/** `32,5 km/h`, `148 bpm`: speed keeps one decimal, the others are whole numbers. */
internal fun formatValue(metric: ChartMetric, value: Double): String {
    val n = if (metric == ChartMetric.Speed) kotlin.math.round(value * 10) / 10.0 else kotlin.math.round(value).toDouble()
    val text = if (n % 1.0 == 0.0) n.toLong().toString() else n.toString().replace('.', ',')
    return "$text ${metric.unit}"
}
