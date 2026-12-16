package fr.armandmgt.selvan.features.planner

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.material3.BottomSheetScaffold
import androidx.compose.material3.Button
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.FilterChip
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.material3.rememberBottomSheetScaffoldState
import java.util.Locale

/** The sports a planned route can have, in the web select's order, with their French labels. */
val PLANNER_SPORTS = listOf(
    "bike" to "Vélo de route",
    "gravel_ride" to "Gravel",
    "mountain_bike_ride" to "VTT",
    "e_bike_ride" to "Vélo électrique",
    "run" to "Course à pied",
    "trail_run" to "Trail",
    "walk" to "Marche",
    "hike" to "Randonnée",
)

object PlannerSheetDefaults {
    /** What shows collapsed: the handle, the distance, D+ and Enregistrer. */
    val PeekHeight: Dp = 130.dp
}

/**
 * The map with the planner's bottom sheet over it: a 130 dp peek (distance, D+,
 * Enregistrer) that drags up to the name, the sport, the elevation profile and
 * Importer un GPX. A successful save calls [onSaved] with the route's id.
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun PlannerScaffold(
    model: PlannerModel,
    projection: Projection,
    cameraTick: () -> Int,
    onClose: () -> Unit,
    onPickGpx: () -> Unit,
    onSaved: (Long) -> Unit,
    modifier: Modifier = Modifier,
    showSummary: Boolean = true,
    map: PlannerMapSlot,
) {
    val state by model.state.collectAsState()
    LaunchedEffect(state.savedRouteId) { state.savedRouteId?.let(onSaved) }

    BottomSheetScaffold(
        scaffoldState = rememberBottomSheetScaffoldState(),
        sheetPeekHeight = PlannerSheetDefaults.PeekHeight,
        modifier = modifier,
        sheetContent = {
            PlannerSheetContent(
                state = state,
                onNameChange = model::setName,
                onSportChange = { model.sport = it },
                onSave = model::save,
                onImport = onPickGpx,
                modifier = Modifier.imePadding(),
            )
        },
    ) {
        // The map runs behind the sheet, so ignore the scaffold's padding.
        PlannerScreen(model, projection, cameraTick, onClose, showSummary = showSummary, map = map)
    }
}

/** The sheet's content, state in and callbacks out, so it renders without a scaffold. */
@Composable
fun PlannerSheetContent(
    state: PlannerState,
    onNameChange: (String) -> Unit,
    onSportChange: (String) -> Unit,
    onSave: () -> Unit,
    onImport: () -> Unit,
    modifier: Modifier = Modifier,
) {
    Column(modifier.fillMaxWidth().testTag("planner-sheet")) {
        PeekRow(state, onSave)
        Column(Modifier.padding(horizontal = 16.dp).padding(bottom = 24.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
            OutlinedTextField(
                value = state.name,
                onValueChange = onNameChange,
                label = { Text("Nom") },
                singleLine = true,
                modifier = Modifier.fillMaxWidth().testTag("planner-name"),
            )
            SportPicker(state.sport, onSportChange)
            ElevationProfile(state.elevationSamples, Modifier.fillMaxWidth().height(80.dp).testTag("planner-profile"))
            OutlinedButton(onClick = onImport, enabled = !state.importing, modifier = Modifier.fillMaxWidth().testTag("planner-import")) {
                Text(if (state.importing) "Import en cours…" else "Importer un GPX")
            }
            state.importError?.let { Message(it, "planner-import-error") }
            state.saveError?.let { Message(it, "planner-save-error") }
        }
    }
}

@Composable
private fun PeekRow(state: PlannerState, onSave: () -> Unit) {
    Row(
        Modifier.fillMaxWidth().height(PlannerSheetDefaults.PeekHeight - 40.dp).padding(horizontal = 16.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(16.dp),
    ) {
        Metric("Distance", formatDistance(state.distanceMeters), Modifier.testTag("planner-distance"))
        Metric("D+", formatGain(state.elevationGainMeters), Modifier.testTag("planner-gain"))
        Spacer(Modifier.weight(1f))
        Button(onClick = onSave, enabled = state.canSave, modifier = Modifier.testTag("planner-save")) {
            Text(if (state.saving) "Enregistrement…" else "Enregistrer")
        }
    }
}

@Composable
private fun Metric(label: String, value: String, modifier: Modifier = Modifier) {
    Column(modifier) {
        Text(value, fontSize = 22.sp, fontWeight = FontWeight.Bold)
        Text(label, fontSize = 12.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
    }
}

@Composable
private fun SportPicker(selected: String, onSelect: (String) -> Unit) {
    Row(Modifier.horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        PLANNER_SPORTS.forEach { (id, label) ->
            FilterChip(
                selected = id == selected,
                onClick = { onSelect(id) },
                label = { Text(label) },
                modifier = Modifier.testTag("planner-sport-$id"),
            )
        }
    }
}

@Composable
private fun Message(text: String, tag: String) {
    Text(text, color = MaterialTheme.colorScheme.error, fontSize = 13.sp, modifier = Modifier.testTag(tag))
}

/** The route's elevation against distance as a filled area; an empty box until there are samples. */
@Composable
fun ElevationProfile(samples: List<Pair<Double, Double>>, modifier: Modifier = Modifier) {
    val line = MaterialTheme.colorScheme.primary
    val fill = line.copy(alpha = 0.18f)
    val empty = MaterialTheme.colorScheme.surfaceVariant
    if (samples.size < 2) {
        Box(modifier.semantics { contentDescription = "Profil d’élévation" }.padding(0.dp)) {
            Canvas(Modifier.fillMaxSize()) { drawRect(empty.copy(alpha = 0.4f)) }
            Text("Le profil apparaît avec le tracé", fontSize = 12.sp, modifier = Modifier.align(Alignment.Center), color = MaterialTheme.colorScheme.onSurfaceVariant)
        }
        return
    }
    Canvas(modifier.semantics { contentDescription = "Profil d’élévation" }) {
        val maxX = samples.maxOf { it.first }.coerceAtLeast(1.0)
        val minY = samples.minOf { it.second }
        val span = (samples.maxOf { it.second } - minY).coerceAtLeast(10.0)
        fun at(s: Pair<Double, Double>) = Offset(
            (s.first / maxX * size.width).toFloat(),
            (size.height - (s.second - minY) / span * size.height * 0.9f - size.height * 0.05f).toFloat(),
        )
        val top = Path().apply {
            moveTo(at(samples.first()).x, at(samples.first()).y)
            samples.drop(1).forEach { lineTo(at(it).x, at(it).y) }
        }
        val area = Path().apply {
            addPath(top)
            lineTo(size.width, size.height)
            lineTo(0f, size.height)
            close()
        }
        drawPath(area, fill)
        drawPath(top, line, style = androidx.compose.ui.graphics.drawscope.Stroke(width = 2.dp.toPx()))
    }
}

fun formatDistance(meters: Double?): String =
    if (meters == null) "—" else String.format(Locale.FRANCE, "%.1f km", meters / 1000.0)

fun formatGain(meters: Double?): String =
    if (meters == null) "—" else String.format(Locale.FRANCE, "%d m", Math.round(meters))
