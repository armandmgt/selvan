package fr.armandmgt.selvan.features.activity

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Button
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.foundation.gestures.detectDragGestures
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.testTagsAsResourceId
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import fr.armandmgt.selvan.R
import fr.armandmgt.selvan.features.record.Sport

sealed interface ActivityDetailState {
    data object Loading : ActivityDetailState
    data class Loaded(val model: ActivityDetailModel) : ActivityDetailState
    data object NotFound : ActivityDetailState
    data object Failed : ActivityDetailState
}

const val MAP_TEST_TAG = "activity-map"
const val ELEVATION_TEST_TAG = "activity-elevation"
const val GEAR_TEST_TAG = "activity-gear"
const val DETAIL_TEST_TAG = "activity-detail"

/** Fills the map's box. The real one is [MapLibreActivityMap]; tests pass a placeholder. */
typealias MapSlot = @Composable (map: ActivityMapModel, modifier: Modifier) -> Unit

@Composable
fun ActivityDetailScreen(
    state: ActivityDetailState,
    mapSlot: MapSlot,
    onGearClick: (GearLine) -> Unit,
    onRetry: () -> Unit,
    modifier: Modifier = Modifier,
    router: ActivityRouter = ActivityRouter {},
    actions: ActivityDetailActions = ActivityDetailActions.None,
    confirmation: Confirmation? = null,
    message: String? = null,
) {
    Box(
        modifier
            .fillMaxSize()
            .background(MaterialTheme.colorScheme.background)
            .semantics { testTagsAsResourceId = true }
            .testTag(DETAIL_TEST_TAG),
    ) {
        when (state) {
            ActivityDetailState.Loading ->
                CircularProgressIndicator(Modifier.align(Alignment.Center))
            ActivityDetailState.NotFound ->
                Message("Cette activité est introuvable.", retry = null)
            ActivityDetailState.Failed ->
                Message("Impossible de charger l'activité.", retry = onRetry)
            is ActivityDetailState.Loaded -> ActivityDetailContent(state.model, mapSlot, onGearClick, router, actions)
        }
        confirmation?.let { ConfirmDialog(it, actions) }
        message?.let { ErrorDialog(it, actions) }
    }
}

@Composable
private fun Message(text: String, retry: (() -> Unit)?) {
    Column(
        Modifier.fillMaxSize().padding(24.dp),
        verticalArrangement = Arrangement.Center,
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        Text(text, style = MaterialTheme.typography.bodyLarge)
        if (retry != null) Button(onClick = retry, modifier = Modifier.padding(top = 16.dp)) { Text("Réessayer") }
    }
}

@Composable
private fun ActivityDetailContent(
    model: ActivityDetailModel,
    mapSlot: MapSlot,
    onGearClick: (GearLine) -> Unit,
    router: ActivityRouter,
    actions: ActivityDetailActions,
) {
    // One selection for the whole screen: scrubbing any chart moves the map marker.
    var selection by remember { mutableStateOf(SelectionState()) }
    var selectedEffort by remember { mutableStateOf<String?>(null) }
    val selectEffort = { effort: EffortRow ->
        // Tapping the selected row again clears it; a row without a GPS range has nothing to highlight.
        val range = effort.range
        if (range != null) {
            val deselect = selectedEffort == effort.key
            selectedEffort = if (deselect) null else effort.key
            selection = selection.copy(rangeS = if (deselect) null else range)
        }
    }
    Column(Modifier.fillMaxSize()) {
    DetailTopBar(model, actions)
    Column(Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(16.dp)) {
        Header(model)
        model.gear?.let { GearRow(it, onGearClick) }
        model.description?.let {
            Text(
                it,
                style = MaterialTheme.typography.bodyMedium,
                modifier = Modifier.padding(top = 12.dp),
            )
        }
        Metrics(model.metrics)
        model.map?.let { baseMap ->
            val map = remember(baseMap, selection) { model.selection.applyTo(baseMap, selection) }
            // MapLibre's view swallows semantics, so the tag sits on this container.
            Box(
                Modifier
                    .padding(vertical = 16.dp)
                    .fillMaxWidth()
                    .height(320.dp)
                    .clip(RoundedCornerShape(16.dp))
                    .testTag(MAP_TEST_TAG),
            ) { mapSlot(map, Modifier.fillMaxSize()) }
        }
        model.elevation?.let { ElevationChart(it) { index -> selection = selection.copy(scrubIndex = index) } }
        model.charts?.let { MetricChartSection(it, onScrub = { index -> selection = selection.copy(scrubIndex = index) }) }
        model.effort?.let { EffortScoreRow(it, router) }
        model.zones.heartRate?.let { ZoneSectionView(it, HR_ZONES_TEST_TAG) }
        model.zones.heartRateHint?.let { ZoneHintView(it, router, HR_HINT_TEST_TAG) }
        model.zones.power?.let { ZoneSectionView(it, POWER_ZONES_TEST_TAG) }
        model.zones.powerHint?.let { ZoneHintView(it, router, POWER_HINT_TEST_TAG) }
        EffortsSections(model.efforts, model.id, selectedEffort, selectEffort, router, actions)
    }
    }
}

@Composable
private fun Header(model: ActivityDetailModel) {
    val icon = Sport.entries.firstOrNull { it.wire == model.sport }?.iconRes ?: R.drawable.ic_bike
    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
        Box(
            Modifier.size(44.dp).clip(CircleShape).background(MaterialTheme.colorScheme.primary.copy(alpha = 0.1f)),
            contentAlignment = Alignment.Center,
        ) {
            Icon(painterResource(icon), contentDescription = null, tint = MaterialTheme.colorScheme.primary)
        }
        Column {
            Text(model.title, style = MaterialTheme.typography.titleLarge, fontWeight = FontWeight.Bold)
            Text(
                model.subtitle.uppercase(),
                style = MaterialTheme.typography.labelSmall,
                color = MaterialTheme.colorScheme.onBackground.copy(alpha = 0.6f),
            )
        }
    }
}

@Composable
private fun GearRow(gear: GearLine, onGearClick: (GearLine) -> Unit) {
    Text(
        gear.name,
        style = MaterialTheme.typography.bodyMedium,
        color = MaterialTheme.colorScheme.primary,
        modifier = Modifier
            .padding(top = 12.dp)
            .testTag(GEAR_TEST_TAG)
            .clickable { onGearClick(gear) },
    )
}

@Composable
private fun Metrics(metrics: List<MetricModel>) {
    if (metrics.isEmpty()) return
    Column(Modifier.padding(top = 16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
        metrics.chunked(2).forEach { row ->
            Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                row.forEach { MetricTile(it, Modifier.weight(1f)) }
                if (row.size == 1) Box(Modifier.weight(1f))
            }
        }
    }
}

@Composable
private fun MetricTile(metric: MetricModel, modifier: Modifier) {
    Column(
        modifier
            .clip(RoundedCornerShape(12.dp))
            .background(MaterialTheme.colorScheme.surfaceVariant)
            .padding(12.dp),
    ) {
        Text(
            metric.label,
            style = MaterialTheme.typography.labelSmall,
            color = MaterialTheme.colorScheme.onSurfaceVariant,
        )
        Text(metric.value, style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.SemiBold)
    }
}

@Composable
private fun ElevationChart(profile: ElevationProfile, onScrub: (Int?) -> Unit) {
    val accent = MaterialTheme.colorScheme.primary
    Column(Modifier.padding(bottom = 16.dp).testTag(ELEVATION_TEST_TAG)) {
        Text(
            "PROFIL ALTIMÉTRIQUE",
            style = MaterialTheme.typography.labelSmall,
            color = MaterialTheme.colorScheme.onBackground.copy(alpha = 0.6f),
            modifier = Modifier.padding(bottom = 8.dp),
        )
        Canvas(
            Modifier
                .fillMaxWidth()
                .height(140.dp)
                .pointerInput(profile) {
                    detectDragGestures(
                        onDragStart = { onScrub(profile.indexAt(it.x / size.width)) },
                        onDragEnd = { onScrub(null) },
                        onDragCancel = { onScrub(null) },
                    ) { change, _ ->
                        change.consume()
                        onScrub(profile.indexAt(change.position.x / size.width))
                    }
                },
        ) {
            val minAlt = profile.minAltitude
            val span = (profile.maxAltitude - minAlt).coerceAtLeast(1.0)
            val total = profile.totalDistance.coerceAtLeast(1.0)
            fun point(i: Int) = Offset(
                x = (profile.distances[i] / total * size.width).toFloat(),
                y = (size.height - (profile.altitudes[i] - minAlt) / span * size.height).toFloat(),
            )
            val line = Path().apply {
                moveTo(point(0).x, point(0).y)
                for (i in 1 until profile.altitudes.size) lineTo(point(i).x, point(i).y)
            }
            val area = Path().apply {
                addPath(line)
                lineTo(point(profile.altitudes.lastIndex).x, size.height)
                lineTo(point(0).x, size.height)
                close()
            }
            drawPath(area, Brush.verticalGradient(listOf(accent.copy(alpha = 0.35f), Color.Transparent)))
            drawPath(line, accent, style = Stroke(width = 2.dp.toPx()))
        }
        Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
            Text(ActivityFormat.elevation(profile.minAltitude), style = MaterialTheme.typography.labelSmall)
            Text(ActivityFormat.elevation(profile.maxAltitude), style = MaterialTheme.typography.labelSmall)
        }
    }
}
