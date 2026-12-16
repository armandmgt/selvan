package fr.armandmgt.selvan.features.activity

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.dp

/** Where native screens hand the next URL: a Hotwire page pushed by the tabs' navigator (ADR 0007). */
fun interface ActivityRouter {
    fun push(path: String)
}

const val EFFORT_TEST_TAG = "activity-effort"
const val EFFORT_LINK_TEST_TAG = "activity-effort-forme"
const val HR_ZONES_TEST_TAG = "activity-hr-zones"
const val POWER_ZONES_TEST_TAG = "activity-power-zones"
const val HR_HINT_TEST_TAG = "activity-hr-hint"
const val POWER_HINT_TEST_TAG = "activity-power-hint"

@Composable
fun EffortScoreRow(effort: EffortScoreModel, router: ActivityRouter, modifier: Modifier = Modifier) {
    Row(
        modifier.fillMaxWidth().padding(vertical = 8.dp).testTag(EFFORT_TEST_TAG),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        Text(
            "SCORE D'EFFORT",
            style = MaterialTheme.typography.labelSmall,
            color = MaterialTheme.colorScheme.onBackground.copy(alpha = 0.6f),
        )
        Text(effort.value.toString(), style = MaterialTheme.typography.headlineSmall, fontWeight = FontWeight.ExtraBold)
        effort.bandLabel?.let { Text(it, style = MaterialTheme.typography.labelMedium) }
        Text(
            "Voir ma forme",
            style = MaterialTheme.typography.bodySmall,
            color = MaterialTheme.colorScheme.primary,
            textAlign = TextAlign.End,
            modifier = Modifier.weight(1f).testTag(EFFORT_LINK_TEST_TAG).clickable { router.push(effort.path()) },
        )
    }
}

@Composable
fun ZoneSectionView(section: ZoneSection, tag: String, modifier: Modifier = Modifier) {
    Column(modifier.fillMaxWidth().padding(vertical = 8.dp).testTag(tag)) {
        Text(
            section.title.uppercase(),
            style = MaterialTheme.typography.labelSmall,
            color = MaterialTheme.colorScheme.onBackground.copy(alpha = 0.6f),
            modifier = Modifier.padding(bottom = 8.dp),
        )
        // The stacked bar: one weighted segment per zone that has time.
        Row(Modifier.fillMaxWidth().height(12.dp).clip(CircleShape).background(MaterialTheme.colorScheme.surfaceVariant)) {
            section.rows.filter { it.percent > 0 }.forEach {
                Box(Modifier.weight(it.percent.toFloat()).height(12.dp).background(Color(it.colorArgb)))
            }
        }
        section.rows.forEach { row ->
            Row(Modifier.fillMaxWidth().padding(top = 6.dp), verticalAlignment = Alignment.CenterVertically) {
                Box(Modifier.size(10.dp).clip(CircleShape).background(Color(row.colorArgb)))
                Text(row.label, style = MaterialTheme.typography.bodySmall, modifier = Modifier.weight(1f).padding(start = 8.dp))
                Text(row.range, style = MaterialTheme.typography.bodySmall, modifier = Modifier.weight(0.6f), textAlign = TextAlign.End)
                Text(row.time, style = MaterialTheme.typography.bodySmall, modifier = Modifier.weight(0.6f), textAlign = TextAlign.End)
                Text("${row.percent} %", style = MaterialTheme.typography.bodySmall, modifier = Modifier.weight(0.4f), textAlign = TextAlign.End)
            }
        }
    }
}

@Composable
fun ZoneHintView(hint: ZoneHint, router: ActivityRouter, tag: String, modifier: Modifier = Modifier) {
    val link = MaterialTheme.colorScheme.primary
    Text(
        buildAnnotatedString {
            append(hint.before)
            withStyle(SpanStyle(color = link)) { append(hint.link) }
            append(hint.after)
        },
        style = MaterialTheme.typography.bodySmall,
        color = MaterialTheme.colorScheme.onBackground.copy(alpha = 0.6f),
        modifier = modifier.padding(vertical = 8.dp).testTag(tag).clickable { router.push(hint.path) },
    )
}
