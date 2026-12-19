package app.selvan.features.planner

import androidx.annotation.DrawableRes
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.gestures.detectDragGestures
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Button
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.FilledTonalIconButton
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.ExperimentalComposeUiApi
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.scale
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.testTagsAsResourceId
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import app.selvan.R
import kotlin.math.roundToInt

/**
 * The map behind the planner, as a slot so tests can pass a placeholder. It
 * must report taps and long-presses in its own pixel space (the same space the
 * [Projection] speaks) and draw the route from the state.
 */
typealias PlannerMapSlot = @Composable (
    state: PlannerState,
    onTap: (ScreenPoint) -> Unit,
    onLongPress: (ScreenPoint) -> Unit,
) -> Unit

/**
 * The planner: a full-screen map, with ✕, undo, redo and clear floating at the
 * top and app-drawn handles over the map.
 *
 * Handles are plain Compose views placed through [projection] and re-placed
 * whenever [cameraTick] changes (every camera frame). Taking the tick as a
 * lambda keeps the read inside this composition, so only the handles recompose.
 */
@OptIn(ExperimentalComposeUiApi::class)
@Composable
fun PlannerScreen(
    model: PlannerModel,
    projection: Projection,
    cameraTick: () -> Int,
    onClose: () -> Unit,
    modifier: Modifier = Modifier,
    showSummary: Boolean = true,
    map: PlannerMapSlot,
) {
    val state by model.state.collectAsState()
    val density = LocalDensity.current.density
    val haptics = LocalHapticFeedback.current

    Box(modifier.fillMaxSize().semantics { testTagsAsResourceId = true }) {
        map(
            state,
            { model.tap(it, projection, PlannerModel.LINE_TOLERANCE_DP * density) },
            {
                // Half the hit area: a long-press on a handle belongs to the handle.
                if (model.longPress(it, projection, PlannerModel.HANDLE_HIT_DP / 2 * density)) {
                    haptics.performHapticFeedback(HapticFeedbackType.LongPress)
                }
            },
        )
        cameraTick() // re-place the handles on every camera frame
        state.waypoints.forEachIndexed { i, waypoint ->
            val moving = state.drag?.takeIf { it.movingIndex == i }
            val at = projection.toScreen(moving?.coordinate ?: waypoint) ?: return@forEachIndexed
            Handle(
                index = i,
                at = at,
                selected = state.selectedIndex == i,
                lifted = moving != null,
                model = model,
                projection = projection,
            )
        }
        TopChrome(model, state, onClose, showSummary)
    }
}

@Composable
private fun Handle(index: Int, at: ScreenPoint, selected: Boolean, lifted: Boolean, model: PlannerModel, projection: Projection) {
    val half = (PlannerModel.HANDLE_HIT_DP / 2 * LocalDensity.current.density).roundToInt()
    var finger by remember(index) { mutableStateOf(at) }
    Box(
        Modifier
            .offset { IntOffset(at.x.roundToInt() - half, at.y.roundToInt() - half) }
            .size(PlannerModel.HANDLE_HIT_DP.dp)
            .testTag("planner-waypoint-${index + 1}")
            .semantics { contentDescription = "Point ${index + 1}" }
            .pointerInput(index) { detectTapGestures { model.toggleSelection(index) } }
            // Draggable at once: no long-press first.
            .pointerInput(index) {
                detectDragGestures(
                    onDragStart = { finger = projection.toScreen(model.state.value.waypoints[index]) ?: at },
                    onDrag = { change, amount ->
                        change.consume()
                        finger = ScreenPoint(finger.x + amount.x, finger.y + amount.y)
                        projection.toCoord(finger)?.let { model.dragTo(index, it) }
                    },
                    onDragEnd = model::endDrag,
                    onDragCancel = model::cancelDrag,
                )
            },
        contentAlignment = Alignment.Center,
    ) { HandleDot(index, selected, lifted) }
}

@Composable
private fun HandleDot(index: Int, selected: Boolean, lifted: Boolean) {
    val accent = MaterialTheme.colorScheme.primary
    val start = index == 0
    val ring = when {
        selected -> MaterialTheme.colorScheme.tertiary
        start -> accent
        else -> Color.White
    }
    Box(
        Modifier
            .scale(if (lifted) 1.35f else 1f)
            .size(PlannerModel.HANDLE_DOT_DP.dp)
            .background(if (start) Color.White else accent, CircleShape)
            .border(if (selected) 4.dp else 3.dp, ring, CircleShape),
        contentAlignment = Alignment.Center,
    ) {
        Text("${index + 1}", fontSize = 11.sp, fontWeight = FontWeight.Bold, color = if (start) accent else Color.White)
    }
}

@Composable
private fun MoreMenu(model: PlannerModel, state: PlannerState) {
    var expanded by remember { mutableStateOf(false) }
    Box {
        FilledTonalIconButton(
            onClick = { expanded = true },
            modifier = Modifier.testTag("planner-more").semantics { contentDescription = "Plus d’actions" },
        ) { Icon(painterResource(R.drawable.ic_more_horiz), contentDescription = null) }
        DropdownMenu(expanded = expanded, onDismissRequest = { expanded = false }) {
            DropdownMenuItem(
                text = { Text("Enregistrer comme nouvel itinéraire") },
                enabled = state.canSave,
                onClick = {
                    expanded = false
                    model.saveAsNew()
                },
                modifier = Modifier.testTag("planner-save-as-new"),
            )
        }
    }
}

@Composable
private fun ChromeButton(@DrawableRes icon: Int, label: String, tag: String, enabled: Boolean = true, onClick: () -> Unit) {
    FilledTonalIconButton(onClick = onClick, enabled = enabled, modifier = Modifier.testTag(tag).semantics { contentDescription = label }) {
        Icon(painterResource(icon), contentDescription = null)
    }
}

@Composable
private fun TopChrome(model: PlannerModel, state: PlannerState, onClose: () -> Unit, showSummary: Boolean) {
    Column(
        Modifier.fillMaxWidth().statusBarsPadding().padding(horizontal = 16.dp, vertical = 8.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            ChromeButton(R.drawable.ic_close, "Fermer", "planner-close", onClick = onClose)
            Spacer(Modifier.weight(1f))
            ChromeButton(R.drawable.ic_undo, "Annuler", "planner-undo", enabled = state.canUndo, onClick = model::undo)
            ChromeButton(R.drawable.ic_redo, "Rétablir", "planner-redo", enabled = state.canRedo, onClick = model::redo)
            ChromeButton(R.drawable.ic_delete, "Effacer", "planner-clear", enabled = state.waypoints.isNotEmpty(), onClick = model::clear)
            if (state.offersSaveAsNew) MoreMenu(model, state)
        }
        state.selectedIndex?.let { i ->
            Button(onClick = model::deleteSelected, modifier = Modifier.testTag("planner-delete-selected")) {
                Text("Supprimer le point ${i + 1}")
            }
        }
        state.error?.let { message ->
            Row(
                Modifier.background(MaterialTheme.colorScheme.errorContainer, RoundedCornerShape(20.dp)).padding(start = 14.dp).testTag("planner-error"),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Text(message, fontSize = 13.sp, color = MaterialTheme.colorScheme.onErrorContainer, modifier = Modifier.weight(1f, fill = false).padding(vertical = 8.dp))
                TextButton(onClick = model::retry) { Text("Réessayer") }
            }
        }
        if (state.waypoints.isEmpty()) {
            Text(
                "Appui long sur la carte pour placer le départ",
                fontSize = 13.sp,
                modifier = Modifier.background(MaterialTheme.colorScheme.surface, RoundedCornerShape(50)).padding(horizontal = 14.dp, vertical = 10.dp),
            )
        }
        if (showSummary) {
            Text(
                state.summary,
                fontFamily = FontFamily.Monospace,
                fontSize = 9.sp,
                color = Color.White,
                modifier = Modifier.background(Color.Black.copy(alpha = 0.8f), RoundedCornerShape(10.dp)).padding(horizontal = 10.dp, vertical = 5.dp).testTag("planner-state"),
            )
        }
    }
}
