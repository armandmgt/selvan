package app.selvan.main

import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.isImeVisible
import androidx.compose.material3.Badge
import androidx.compose.material3.BadgedBox
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.NavigationBar
import androidx.compose.material3.NavigationBarItem
import androidx.compose.material3.NavigationBarItemDefaults
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.colorResource
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import dev.hotwire.navigation.tabs.HotwireBottomTab
import app.selvan.R
import app.selvan.ui.theme.SelvanTheme

/**
 * The app-owned tab bar. Each tab hosts its own Hotwire navigator (see
 * [MainActivity]); this only draws the bar and reports taps and the keyboard.
 */
@OptIn(ExperimentalLayoutApi::class)
@Composable
fun AppTabBar(
    state: TabBarState,
    tabs: List<HotwireBottomTab>,
    onTabSelected: (index: Int) -> Unit,
    onTabReselected: (index: Int) -> Unit,
    onKeyboardVisibleChanged: (Boolean) -> Unit,
) {
    val imeVisible = WindowInsets.isImeVisible
    LaunchedEffect(imeVisible) { onKeyboardVisibleChanged(imeVisible) }

    SelvanTheme {
        TabBar(state, tabs, onTabSelected, onTabReselected)
    }
}

/**
 * The bar itself. Renders nothing, not a transparent bar, when
 * [TabBarState.barVisible] is false, so the host ComposeView collapses and the
 * navigator hosts reclaim its space.
 */
@Composable
fun TabBar(
    state: TabBarState,
    tabs: List<HotwireBottomTab>,
    onTabSelected: (index: Int) -> Unit,
    onTabReselected: (index: Int) -> Unit,
) {
    if (!state.barVisible) return

    val colors = MaterialTheme.colorScheme
    val muted = colorResource(R.color.brand_base_content_muted)
    NavigationBar(
        containerColor = colors.surface,
        contentColor = colors.onSurface,
        // daisyUI is flat: no elevation tint over the base colour.
        tonalElevation = 0.dp,
    ) {
        tabs.forEachIndexed { index, tab ->
            val selected = tab.configuration.name == state.selectedTab
            val badge = if (tab.configuration.name == TabBarState.DASHBOARD_TAB) state.dashboardBadge else 0
            // A labelled NavigationBarItem drops its icon's semantics, the badge's included.
            val badgeLabel = if (badge > 0) pluralStringResource(R.plurals.tab_notifications, badge, tab.title, badge) else null
            NavigationBarItem(
                modifier = Modifier.semantics { badgeLabel?.let { contentDescription = it } },
                selected = selected,
                onClick = { if (selected) onTabReselected(index) else onTabSelected(index) },
                icon = {
                    BadgedBox(badge = {
                        if (badge > 0) Badge { Text(if (badge > 99) "99+" else badge.toString()) }
                    }) { Icon(painterResource(tab.iconResId), contentDescription = null) }
                },
                label = { Text(tab.title) },
                // The app's accent on a soft accent pill, muted otherwise; never
                // Material's default green selection pill.
                colors = NavigationBarItemDefaults.colors(
                    indicatorColor = colorResource(R.color.brand_primary_container),
                    selectedIconColor = colors.primary,
                    selectedTextColor = colors.primary,
                    unselectedIconColor = muted,
                    unselectedTextColor = muted,
                ),
            )
        }
    }
}
