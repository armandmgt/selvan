package app.selvan.features.dashboard

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Button
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.pulltorefresh.PullToRefreshBox
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.key
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.colorResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import app.selvan.R
import app.selvan.features.activities.ActivityRow
import kotlin.math.roundToLong

/** What the screen can do; the fragment wires these to the model and the router. */
class DashboardActions(
    val onSelectPeriod: (PeriodKey) -> Unit = {},
    val onDraftChanged: (id: Long, text: String) -> Unit = { _, _ -> },
    val onSaveName: (id: Long) -> Unit = {},
    val onRefresh: () -> Unit = {},
    /** A path the injected router hands to Hotwire (`/gears/3`, `/activities/12`, `/records`). */
    val route: (path: String) -> Unit = {},
)

/** [greeting] is the user's display name; null greets without one. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun DashboardScreen(state: DashboardState, actions: DashboardActions, greeting: String? = null) {
    val dashboard = state.dashboard
    when {
        dashboard != null -> PullToRefreshBox(
            isRefreshing = state.loading,
            onRefresh = actions.onRefresh,
            modifier = Modifier.fillMaxSize(),
        ) { DashboardContent(state, dashboard, actions, greeting) }

        state.error != null -> Column(
            Modifier.fillMaxSize().padding(24.dp),
            verticalArrangement = Arrangement.Center,
            horizontalAlignment = Alignment.CenterHorizontally,
        ) {
            Text(state.error, textAlign = TextAlign.Center)
            TextButton(onClick = actions.onRefresh) { Text("Réessayer") }
        }

        else -> Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) { CircularProgressIndicator() }
    }
}

@Composable
private fun DashboardContent(state: DashboardState, dashboard: Dashboard, actions: DashboardActions, greeting: String?) {
    val listState = rememberLazyListState()
    LaunchedEffect(state.scrollToTop) { if (state.scrollToTop > 0) listState.animateScrollToItem(0) }

    LazyColumn(
        state = listState,
        modifier = Modifier.fillMaxSize().testTag("dashboard"),
        contentPadding = androidx.compose.foundation.layout.PaddingValues(16.dp),
        verticalArrangement = Arrangement.spacedBy(20.dp),
    ) {
        if (dashboard.awaitingName.isNotEmpty()) item("naming") { NamePrompts(dashboard.awaitingName, state, actions) }
        if (dashboard.overdueComponents.isNotEmpty()) item("overdue") { DueComponents(dashboard.overdueComponents, actions) }
        item("greeting") { Greeting(greeting) }
        item("periods") { PeriodToggle(state.period, actions.onSelectPeriod) }
        dashboard.period(state.period)?.let { period ->
            item("period") { PeriodPanel(period) }
            if (state.period == PeriodKey.All) {
                recordsSection(dashboard.records, actions)?.let { section -> item("records") { section() } }
            }
        }
        item("recent") { RecentActivities(dashboard, actions) }
    }
}

@Composable
private fun SectionTitle(text: String) {
    Text(
        text.uppercase(),
        fontSize = 13.sp,
        fontWeight = FontWeight.Bold,
        color = MaterialTheme.colorScheme.onSurfaceVariant,
    )
}

@Composable
private fun Greeting(name: String?) {
    Text(
        if (name.isNullOrBlank()) "Bonjour" else "Bonjour, $name",
        fontSize = 26.sp,
        fontWeight = FontWeight.ExtraBold,
    )
}

@Composable
private fun PeriodToggle(selected: PeriodKey, onSelect: (PeriodKey) -> Unit) {
    val outline = MaterialTheme.colorScheme.outlineVariant
    Row(Modifier.fillMaxWidth()) {
        PeriodKey.entries.forEach { key ->
            val active = key == selected
            Box(
                Modifier
                    .weight(1f)
                    .background(if (active) MaterialTheme.colorScheme.onSurface else MaterialTheme.colorScheme.surface)
                    .clickable { onSelect(key) }
                    .padding(vertical = 10.dp),
                contentAlignment = Alignment.Center,
            ) {
                Text(
                    key.tab,
                    fontSize = 13.sp,
                    fontWeight = FontWeight.SemiBold,
                    color = if (active) MaterialTheme.colorScheme.surface else MaterialTheme.colorScheme.onSurface,
                )
            }
        }
    }
    Box(Modifier.fillMaxWidth().height(1.dp).background(outline))
}

@Composable
private fun NamePrompts(rows: List<AwaitingName>, state: DashboardState, actions: DashboardActions) {
    Card(colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surfaceVariant)) {
        Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Text("Vos dernières sorties", fontWeight = FontWeight.SemiBold, fontSize = 16.sp)
            Text(
                "Donnez-leur un petit nom pour les retrouver plus facilement.",
                fontSize = 14.sp,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
            rows.forEach { row ->
                // Keyed so a named row takes its focus with it, not handing it to the next activity's field.
                key(row.id) { NamePrompt(row, state.namingFor(row.id), actions) }
            }
        }
    }
}

@Composable
private fun NamePrompt(row: AwaitingName, naming: Naming, actions: DashboardActions) {
    Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
        Text(
            DashboardFormat.awaitingNameHeader(row),
            fontSize = 12.sp,
            fontWeight = FontWeight.SemiBold,
            color = MaterialTheme.colorScheme.onSurfaceVariant,
        )
        Row(verticalAlignment = Alignment.Top, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            OutlinedTextField(
                value = naming.draft,
                onValueChange = { actions.onDraftChanged(row.id, it) },
                placeholder = { Text("Ex : Sortie du matin") },
                singleLine = true,
                isError = naming.error != null,
                modifier = Modifier.weight(1f).testTag("dashboard_name_field_${row.id}"),
            )
            Button(
                onClick = { actions.onSaveName(row.id) },
                enabled = !naming.saving,
                modifier = Modifier.padding(top = 4.dp).testTag("dashboard_name_save_${row.id}"),
            ) { Text("Enregistrer") }
        }
        naming.error?.let {
            Text(it, color = MaterialTheme.colorScheme.error, fontSize = 12.sp, modifier = Modifier.testTag("dashboard_name_error_${row.id}"))
        }
    }
}

@Composable
private fun DueComponents(components: List<OverdueComponent>, actions: DashboardActions) {
    Card(colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surfaceVariant)) {
        Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
            Text("Entretien à prévoir", fontWeight = FontWeight.SemiBold, fontSize = 16.sp)
            components.forEach { component ->
                Text(
                    DashboardLabels.component(component),
                    fontSize = 14.sp,
                    modifier = Modifier.fillMaxWidth().clickable { actions.route(component.gearPath()) }.padding(vertical = 8.dp),
                )
            }
        }
    }
}

@Composable
private fun PeriodPanel(period: Period) {
    val labels = DashboardFormat.labels(period)
    val colors = MaterialTheme.colorScheme
    val outline = colors.outlineVariant
    Column(verticalArrangement = Arrangement.spacedBy(14.dp)) {
        Column(
            Modifier
                .fillMaxWidth()
                .clip(RoundedCornerShape(12.dp))
                .background(colors.primary.copy(alpha = 0.10f))
                .padding(18.dp),
        ) {
            Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
                Column(Modifier.weight(1f)) {
                    Text(labels.hero.uppercase(), fontSize = 12.sp, fontWeight = FontWeight.SemiBold, color = colors.onSurfaceVariant)
                    Row(verticalAlignment = Alignment.Bottom, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                        Text(DashboardFormat.kilometers(period.distance), fontSize = 40.sp, fontWeight = FontWeight.ExtraBold, color = colors.primary)
                        Text("km", fontSize = 16.sp, color = colors.onSurfaceVariant, modifier = Modifier.padding(bottom = 6.dp))
                        period.deltaPct?.let { Delta(it) }
                    }
                }
                Column(horizontalAlignment = Alignment.End) {
                    Text(
                        DashboardFormat.grouped(period.activeCount.toLong()) + (labels.totalBuckets?.let { " / $it" } ?: ""),
                        fontSize = 24.sp,
                        fontWeight = FontWeight.ExtraBold,
                    )
                    Text(labels.activeUnit, fontSize = 11.sp, color = colors.onSurfaceVariant)
                }
            }
            Bars(DashboardFormat.bars(period.buckets))
            Row(Modifier.fillMaxWidth().padding(top = 6.dp), horizontalArrangement = Arrangement.SpaceBetween) {
                Text(labels.rangeStart, fontSize = 10.5.sp, color = colors.onSurfaceVariant)
                Text(labels.rangeEnd, fontSize = 10.5.sp, color = colors.onSurfaceVariant)
            }
        }
        Card(
            colors = CardDefaults.cardColors(containerColor = colors.surface),
            border = BorderStroke(1.dp, outline),
        ) {
            Row(Modifier.fillMaxWidth()) {
                Stat(DashboardFormat.grouped(period.count.toLong()), "", DashboardFormat.sorties(period.count), Modifier.weight(1f))
                Stat(DashboardFormat.hours(period.movingTime), "", "Temps", Modifier.weight(1f))
                Stat(DashboardFormat.elevation(period.elevationGain), " m", "D+", Modifier.weight(1f))
            }
        }
    }
}

@Composable
private fun Delta(deltaPct: Int) {
    val up = deltaPct >= 0
    Text(
        (if (up) "▲ " else "▼ ") + DashboardFormat.deltaLabel(deltaPct),
        fontSize = 12.sp,
        fontWeight = FontWeight.Bold,
        color = if (up) colorResource(R.color.brand_secondary) else MaterialTheme.colorScheme.error,
        modifier = Modifier.padding(bottom = 8.dp),
    )
}

@Composable
private fun Bars(bars: List<Bar>) {
    val colors = MaterialTheme.colorScheme
    Row(
        Modifier.fillMaxWidth().height(78.dp).padding(top = 16.dp),
        horizontalArrangement = Arrangement.spacedBy(5.dp),
        verticalAlignment = Alignment.Bottom,
    ) {
        bars.forEach { bar ->
            val color: Color = when (bar.state) {
                BarState.Current -> colors.primary
                BarState.Active -> colors.primary.copy(alpha = 0.4f)
                BarState.Empty -> colorResource(R.color.brand_base_300)
            }
            Box(
                Modifier
                    .weight(1f)
                    .fillMaxHeight(bar.height)
                    .clip(RoundedCornerShape(topStart = 3.dp, topEnd = 3.dp))
                    .background(color),
            )
        }
    }
}

@Composable
private fun Stat(value: String, unit: String, label: String, modifier: Modifier) {
    Column(modifier.padding(14.dp)) {
        Row(verticalAlignment = Alignment.Bottom) {
            Text(value, fontSize = 22.sp, fontWeight = FontWeight.ExtraBold)
            if (unit.isNotEmpty()) Text(unit, fontSize = 12.sp, color = MaterialTheme.colorScheme.onSurfaceVariant)
        }
        Text(label.uppercase(), fontSize = 11.sp, fontWeight = FontWeight.SemiBold, color = MaterialTheme.colorScheme.onSurfaceVariant)
    }
}

/** Null when the user has no record in either category. */
private fun recordsSection(records: Records, actions: DashboardActions): (@Composable () -> Unit)? {
    if (records.cycling == null && records.running == null) return null
    return {
        Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
            Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween, verticalAlignment = Alignment.CenterVertically) {
                SectionTitle("Records personnels")
                TextButton(onClick = { actions.route("/records") }) { Text("Tous les records") }
            }
            records.cycling?.let { RecordCard("Cyclisme", DashboardLabels.recordRows(it, showElevation = true), actions) }
            records.running?.let { RecordCard("Course", DashboardLabels.recordRows(it, showElevation = false), actions) }
        }
    }
}

@Composable
private fun RecordCard(title: String, rows: List<RecordRow>, actions: DashboardActions) {
    Card(
        colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surface),
        border = BorderStroke(1.dp, MaterialTheme.colorScheme.outlineVariant),
    ) {
        Column(Modifier.padding(14.dp)) {
            Text(title, fontWeight = FontWeight.Bold, fontSize = 14.sp)
            rows.forEach { row ->
                Row(
                    Modifier.fillMaxWidth().clickable { actions.route(row.path) }.padding(vertical = 8.dp),
                    horizontalArrangement = Arrangement.SpaceBetween,
                ) {
                    Text(row.label, fontSize = 13.sp, color = MaterialTheme.colorScheme.onSurfaceVariant, maxLines = 1, overflow = TextOverflow.Ellipsis)
                    Text(row.value, fontWeight = FontWeight.Bold, color = MaterialTheme.colorScheme.primary)
                }
            }
        }
    }
}

@Composable
private fun RecentActivities(dashboard: Dashboard, actions: DashboardActions) {
    Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
        SectionTitle("Activités récentes")
        if (dashboard.recent.isEmpty()) {
            Text("Aucune activité pour le moment.", color = MaterialTheme.colorScheme.onSurfaceVariant)
        } else {
            dashboard.recent.forEach { activity -> ActivityRow(activity, onClick = { actions.route("/activities/${activity.id}") }) }
        }
    }
}

data class RecordRow(val label: String, val value: String, val path: String)

/** Labels the screen derives from the JSON. */
object DashboardLabels {
    /** `chaîne — 130 / 100 km`: how far the component has gone against its interval. */
    fun component(component: OverdueComponent): String {
        val km = (component.progress * component.serviceIntervalKm).roundToLong()
        val name = component.nickname?.takeIf { it.isNotBlank() } ?: component.kind.replace('_', ' ')
        return "${component.gearName} · $name — ${DashboardFormat.grouped(km)} / ${DashboardFormat.grouped(component.serviceIntervalKm.toLong())} km"
    }

    /** Running omits elevation, as on the web. */
    fun recordRows(set: RecordSet, showElevation: Boolean): List<RecordRow> = listOfNotNull(
        set.longestDistance?.let { RecordRow("Plus longue distance", DashboardFormat.recordDistance(it.value), it.activityPath()) },
        if (showElevation) set.mostElevation?.let { RecordRow("Dénivelé max", DashboardFormat.recordElevation(it.value), it.activityPath()) } else null,
        set.fastestSpeed?.let { RecordRow("Vitesse max", DashboardFormat.recordSpeed(it.value), it.activityPath()) },
    )
}
