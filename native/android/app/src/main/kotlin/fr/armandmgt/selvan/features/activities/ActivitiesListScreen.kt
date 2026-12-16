package fr.armandmgt.selvan.features.activities

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.background
import androidx.compose.material3.Button
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.pulltorefresh.PullToRefreshBox
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.snapshotFlow
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.testTagsAsResourceId
import androidx.compose.ui.res.colorResource
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.runtime.collectAsState
import fr.armandmgt.selvan.R
import fr.armandmgt.selvan.features.record.Sport
import kotlinx.coroutines.flow.Flow

/** Wires the stateless [ActivitiesListContent] to its [ActivitiesListModel]. */
@Composable
fun ActivitiesListScreen(model: ActivitiesListModel, modifier: Modifier = Modifier) {
    val state by model.state.collectAsState()
    ActivitiesListContent(
        state = state,
        scrollToTop = model.scrollToTop,
        onRefresh = model::onPullToRefresh,
        onRetry = model::onRetry,
        onLoadMore = model::loadMore,
        onRowClick = model::onRowTapped,
        modifier = modifier,
    )
}

/** How close to the end of the loaded rows the next page starts loading. */
private const val PREFETCH_DISTANCE = 5

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun ActivitiesListContent(
    state: ActivitiesListState,
    scrollToTop: Flow<Unit>,
    onRefresh: () -> Unit,
    onRetry: () -> Unit,
    onLoadMore: () -> Unit,
    onRowClick: (ActivitySummary) -> Unit,
    modifier: Modifier = Modifier,
) {
    val listState = rememberLazyListState()

    LaunchedEffect(scrollToTop) { scrollToTop.collect { listState.animateScrollToItem(0) } }
    LaunchedEffect(listState, state.items.size) {
        snapshotFlow {
            val last = listState.layoutInfo.visibleItemsInfo.lastOrNull()?.index ?: -1
            last >= state.items.size - PREFETCH_DISTANCE
        }.collect { nearEnd -> if (nearEnd && state.items.isNotEmpty()) onLoadMore() }
    }

    PullToRefreshBox(
        isRefreshing = state.pulling,
        onRefresh = onRefresh,
        modifier = modifier
            .fillMaxSize()
            .background(MaterialTheme.colorScheme.background)
            .semantics { testTagsAsResourceId = true },
    ) {
        when (state.phase) {
            ListPhase.Loading -> Box(Modifier.fillMaxSize().testTag("activities_loading"), Alignment.Center) {
                CircularProgressIndicator()
            }

            ListPhase.Empty -> Message(
                text = stringResource(R.string.activities_empty),
                modifier = Modifier.testTag("activities_empty"),
            )

            ListPhase.Error -> Message(
                text = stringResource(R.string.activities_error),
                actionLabel = stringResource(R.string.activities_retry),
                onAction = onRetry,
                modifier = Modifier.testTag("activities_error"),
            )

            ListPhase.Content -> LazyColumn(Modifier.fillMaxSize().testTag("activities_list"), state = listState) {
                items(state.items, key = { it.id }) { activity ->
                    ActivityRow(activity, onClick = { onRowClick(activity) })
                    HorizontalDivider(color = MaterialTheme.colorScheme.surfaceVariant)
                }
                if (state.loadingMore) {
                    item(key = "loading_more") {
                        Box(Modifier.fillMaxWidth().padding(16.dp), Alignment.Center) {
                            CircularProgressIndicator(Modifier.size(24.dp), strokeWidth = 2.dp)
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun Message(
    text: String,
    modifier: Modifier = Modifier,
    actionLabel: String? = null,
    onAction: () -> Unit = {},
) {
    Column(
        modifier.fillMaxSize().padding(32.dp),
        verticalArrangement = Arrangement.Center,
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        Text(text, style = MaterialTheme.typography.bodyLarge, color = MaterialTheme.colorScheme.onSurface)
        if (actionLabel != null) {
            Spacer(Modifier.size(16.dp))
            Button(onClick = onAction) { Text(actionLabel) }
        }
    }
}

/**
 * One activity row: sport glyph, name and "place · date", with distance,
 * moving time and climbing on the right. Reused by the dashboard's recent
 * activities.
 */
@Composable
fun ActivityRow(activity: ActivitySummary, onClick: () -> Unit, modifier: Modifier = Modifier) {
    val sport = Sport.entries.firstOrNull { it.wire == activity.sport }
    val muted = colorResource(R.color.brand_base_content_muted)
    Row(
        modifier
            .fillMaxWidth()
            .background(MaterialTheme.colorScheme.surface)
            .clickable(onClick = onClick)
            .padding(horizontal = 16.dp, vertical = 12.dp)
            .testTag("activity_row_${activity.id}"),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Box(
            Modifier.size(40.dp).clip(CircleShape).background(MaterialTheme.colorScheme.surfaceVariant),
            Alignment.Center,
        ) {
            Icon(
                painterResource(sport?.iconRes ?: R.drawable.ic_bike),
                contentDescription = sport?.let { stringResource(it.nameRes) },
                tint = MaterialTheme.colorScheme.primary,
            )
        }
        Spacer(Modifier.width(12.dp))
        Column(Modifier.weight(1f)) {
            Text(
                activity.name,
                style = MaterialTheme.typography.bodyLarge,
                fontWeight = FontWeight.SemiBold,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
                color = MaterialTheme.colorScheme.onSurface,
            )
            val subtitle = ActivityFormat.subtitle(activity)
            if (subtitle.isNotEmpty()) {
                Text(subtitle, style = MaterialTheme.typography.bodySmall, color = muted, maxLines = 1, overflow = TextOverflow.Ellipsis)
            }
        }
        Spacer(Modifier.width(12.dp))
        Column(horizontalAlignment = Alignment.End) {
            ActivityFormat.distance(activity.distance)?.let {
                Text(it, style = MaterialTheme.typography.bodyLarge, fontWeight = FontWeight.SemiBold, color = MaterialTheme.colorScheme.onSurface)
            }
            val secondary = listOfNotNull(
                ActivityFormat.duration(activity.movingTime),
                ActivityFormat.elevation(activity.totalElevationGain)?.let { "↑ $it" },
            ).joinToString("  ")
            Text(secondary, style = MaterialTheme.typography.bodySmall, color = muted)
        }
    }
}
