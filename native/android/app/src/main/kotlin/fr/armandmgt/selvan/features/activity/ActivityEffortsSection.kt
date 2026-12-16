package fr.armandmgt.selvan.features.activity

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.font.FontStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp

const val BEST_EFFORTS_TEST_TAG = "activity-best-efforts"
const val SEGMENTS_TEST_TAG = "activity-segments"
const val CREATE_SEGMENT_TEST_TAG = "activity-create-segment"
const val SHARE_TEST_TAG = "activity-share"
const val MENU_TEST_TAG = "activity-menu"
const val MODIFY_TEST_TAG = "activity-modify"
const val DELETE_TEST_TAG = "activity-delete"
const val CONFIRM_TEST_TAG = "activity-confirm"
const val ERROR_TEST_TAG = "activity-error"

fun effortTag(effort: EffortRow) = "effort-${effort.key}"
fun effortActionTag(effort: EffortRow) = "effort-action-${effort.key}"
fun leaderboardTag(effort: EffortRow) = "effort-leaderboard-${effort.key}"
fun visibilityTag(visibility: Visibility) = "activity-visibility-${visibility.wire}"

/** The nav bar: Partager (only with a link) and the "⋯" menu. No "Retour à la liste". */
@Composable
fun DetailTopBar(model: ActivityDetailModel, actions: ActivityDetailActions) {
    var menuOpen by remember { mutableStateOf(false) }
    Row(
        Modifier.fillMaxWidth().padding(horizontal = 8.dp),
        horizontalArrangement = Arrangement.End,
        verticalAlignment = Alignment.CenterVertically,
    ) {
        if (model.canShare) {
            TextButton(onClick = actions::onShare, modifier = Modifier.testTag(SHARE_TEST_TAG)) { Text("Partager") }
        }
        TextButton(onClick = { menuOpen = true }, modifier = Modifier.testTag(MENU_TEST_TAG)) {
            Text("⋯", style = MaterialTheme.typography.titleLarge)
        }
        DropdownMenu(expanded = menuOpen, onDismissRequest = { menuOpen = false }) {
            Visibility.entries.forEach { option ->
                DropdownMenuItem(
                    text = {
                        Column {
                            Text(
                                (if (option == model.visibility) "✓ " else "") + option.label,
                                fontWeight = if (option == model.visibility) FontWeight.Bold else FontWeight.Normal,
                            )
                            Text(option.hint, style = MaterialTheme.typography.labelSmall)
                        }
                    },
                    onClick = {
                        menuOpen = false
                        actions.onVisibility(option)
                    },
                    modifier = Modifier.testTag(visibilityTag(option)),
                )
            }
            HorizontalDivider()
            DropdownMenuItem(
                text = { Text("Modifier") },
                onClick = {
                    menuOpen = false
                    actions.onModify()
                },
                modifier = Modifier.testTag(MODIFY_TEST_TAG),
            )
            DropdownMenuItem(
                text = { Text("Supprimer", color = MaterialTheme.colorScheme.error) },
                onClick = {
                    menuOpen = false
                    actions.onDeleteRequested()
                },
                modifier = Modifier.testTag(DELETE_TEST_TAG),
            )
        }
    }
}

/** "Meilleurs efforts" (when there are any) and "Segments". */
@Composable
fun EffortsSections(
    efforts: EffortsModel,
    activityId: Long,
    selectedKey: String?,
    onSelect: (EffortRow) -> Unit,
    router: ActivityRouter,
    actions: ActivityDetailActions,
) {
    if (efforts.best.isNotEmpty()) {
        EffortsList("MEILLEURS EFFORTS", BEST_EFFORTS_TEST_TAG, efforts.best, selectedKey, onSelect, router, actions)
    }
    Column(Modifier.padding(top = 16.dp).testTag(SEGMENTS_TEST_TAG)) {
        Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
            SectionLabel("SEGMENTS", Modifier.weight(1f))
            if (efforts.canCreateSegment) {
                TextButton(
                    onClick = { router.push("/activities/$activityId/segments/new") },
                    modifier = Modifier.testTag(CREATE_SEGMENT_TEST_TAG),
                ) { Text("Créer un segment") }
            }
        }
        if (efforts.segments.isEmpty()) {
            Text(
                "Aucun segment parcouru.",
                style = MaterialTheme.typography.bodySmall,
                modifier = Modifier.alpha(0.6f),
            )
        } else {
            EffortRows(efforts.segments, selectedKey, onSelect, router, actions)
        }
    }
}

@Composable
private fun EffortsList(
    title: String,
    tag: String,
    rows: List<EffortRow>,
    selectedKey: String?,
    onSelect: (EffortRow) -> Unit,
    router: ActivityRouter,
    actions: ActivityDetailActions,
) {
    Column(Modifier.padding(top = 16.dp).testTag(tag)) {
        SectionLabel(title)
        EffortRows(rows, selectedKey, onSelect, router, actions)
    }
}

@Composable
private fun SectionLabel(text: String, modifier: Modifier = Modifier) {
    Text(
        text,
        style = MaterialTheme.typography.labelSmall,
        color = MaterialTheme.colorScheme.onBackground.copy(alpha = 0.6f),
        modifier = modifier.padding(bottom = 8.dp),
    )
}

@Composable
private fun EffortRows(
    rows: List<EffortRow>,
    selectedKey: String?,
    onSelect: (EffortRow) -> Unit,
    router: ActivityRouter,
    actions: ActivityDetailActions,
) {
    Column(Modifier.clip(RoundedCornerShape(12.dp)).background(MaterialTheme.colorScheme.surfaceVariant)) {
        rows.forEachIndexed { index, row ->
            if (index > 0) HorizontalDivider()
            EffortRowView(row, row.key == selectedKey, onSelect, router, actions)
        }
    }
}

@Composable
private fun EffortRowView(
    row: EffortRow,
    selected: Boolean,
    onSelect: (EffortRow) -> Unit,
    router: ActivityRouter,
    actions: ActivityDetailActions,
) {
    val background = if (selected) MaterialTheme.colorScheme.secondary.copy(alpha = 0.15f) else androidx.compose.ui.graphics.Color.Transparent
    Row(
        Modifier.fillMaxWidth().background(background).alpha(if (row.removed) 0.5f else 1f),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Row(
            Modifier
                .weight(1f)
                .testTag(effortTag(row))
                .clickable { onSelect(row) }
                .padding(horizontal = 12.dp, vertical = 10.dp),
            horizontalArrangement = Arrangement.spacedBy(10.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Text(row.title, fontWeight = FontWeight.SemiBold, modifier = Modifier.weight(1f))
            Text(row.value, style = MaterialTheme.typography.bodyMedium)
            row.rate?.let { Text(it, style = MaterialTheme.typography.labelSmall, modifier = Modifier.alpha(0.6f)) }
            row.badge?.let { RankBadge(it, first = it == "PR") }
            if (row.removed) Text("Retiré", style = MaterialTheme.typography.labelSmall, fontStyle = FontStyle.Italic)
            if (row.isPrivate) Text("Privé", style = MaterialTheme.typography.labelSmall)
        }
        when (row.kind) {
            EffortRow.Kind.Best -> TextButton(
                onClick = { actions.onEffortActionRequested(row) },
                modifier = Modifier.testTag(effortActionTag(row)),
            ) { Text(if (row.removed) "Rétablir" else "Retirer") }
            EffortRow.Kind.Segment -> TextButton(
                onClick = { row.segmentId?.let { router.push("/segments/$it") } },
                modifier = Modifier.testTag(leaderboardTag(row)),
            ) { Text("Classement") }
        }
    }
}

@Composable
private fun RankBadge(text: String, first: Boolean) {
    val color = if (first) androidx.compose.ui.graphics.Color(0xFFF2B01E) else MaterialTheme.colorScheme.outline.copy(alpha = 0.25f)
    Text(
        text,
        style = MaterialTheme.typography.labelSmall,
        fontWeight = FontWeight.SemiBold,
        modifier = Modifier.clip(RoundedCornerShape(50)).background(color).padding(horizontal = 8.dp, vertical = 2.dp),
    )
}

@Composable
fun ConfirmDialog(confirmation: Confirmation, actions: ActivityDetailActions) {
    AlertDialog(
        onDismissRequest = actions::onDismissConfirm,
        text = { Text(confirmation.title) },
        confirmButton = {
            TextButton(onClick = actions::onConfirm, modifier = Modifier.testTag(CONFIRM_TEST_TAG)) {
                Text(confirmation.confirmLabel)
            }
        },
        dismissButton = { TextButton(onClick = actions::onDismissConfirm) { Text("Annuler") } },
    )
}

@Composable
fun ErrorDialog(message: String, actions: ActivityDetailActions) {
    AlertDialog(
        onDismissRequest = actions::onDismissMessage,
        text = { Text(message, modifier = Modifier.testTag(ERROR_TEST_TAG)) },
        confirmButton = { TextButton(onClick = actions::onDismissMessage) { Text("OK") } },
    )
}
