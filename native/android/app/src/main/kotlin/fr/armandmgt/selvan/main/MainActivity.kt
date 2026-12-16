package fr.armandmgt.selvan.main

import android.content.Intent
import android.content.res.ColorStateList
import android.os.Bundle
import android.view.View
import android.widget.TextView
import androidx.activity.enableEdgeToEdge
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.platform.ComposeView
import androidx.compose.ui.platform.ViewCompositionStrategy
import androidx.core.content.ContextCompat
import androidx.core.view.isVisible
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.lifecycleScope
import androidx.lifecycle.repeatOnLifecycle
import androidx.navigation.NavController
import com.google.android.material.floatingactionbutton.FloatingActionButton
import dev.hotwire.navigation.activities.HotwireActivity
import dev.hotwire.navigation.navigator.Navigator
import dev.hotwire.navigation.tabs.navigatorConfigurations
import dev.hotwire.navigation.util.applyDefaultImeWindowInsets
import fr.armandmgt.selvan.BuildConfig
import fr.armandmgt.selvan.R
import fr.armandmgt.selvan.SelvanApplication
import fr.armandmgt.selvan.features.activities.TabEvents
import fr.armandmgt.selvan.features.dashboard.TabReselections
import fr.armandmgt.selvan.features.record.RecordingActivity
import fr.armandmgt.selvan.features.record.RecordingHandoff
import fr.armandmgt.selvan.features.record.data.RecordingDatabase
import kotlinx.coroutines.launch

/**
 * Hosts one Hotwire navigator per tab. The tab bar is app-owned ([AppTabBar],
 * Compose): this activity keeps which tab is shown, which navigator host is
 * visible, and the [TabBarState] the bar, FAB and badge render from.
 */
class MainActivity : HotwireActivity() {
    private lateinit var recordFab: FloatingActionButton
    private lateinit var unsentBadge: TextView
    private lateinit var menuButton: View

    private var tabBarState by mutableStateOf(TabBarState())

    // A finished recording parks its handoff and asks for the review, which is
    // the web `/activities/new`, presented modally by the path config.
    private val recordLauncher =
        registerForActivityResult(ActivityResultContracts.StartActivityForResult()) { result ->
            if (result.resultCode != RESULT_OK) return@registerForActivityResult
            if (!(result.data?.getBooleanExtra(RecordingActivity.EXTRA_OPEN_REVIEW, false) ?: false)) {
                return@registerForActivityResult
            }
            delegate.currentNavigator?.route("${BuildConfig.BASE_URL}/activities/new")
        }

    override fun onCreate(savedInstanceState: Bundle?) {
        enableEdgeToEdge()
        super.onCreate(savedInstanceState)
        setContentView(R.layout.activity_main)
        findViewById<View>(R.id.root).applyDefaultImeWindowInsets()

        // Resolve the FAB before the tabs load: their navigator hosts can become
        // ready (→ onNavigatorReady) as part of that, and the modal listener there
        // touches recordFab.
        recordFab = findViewById(R.id.record_fab)
        unsentBadge = findViewById(R.id.record_fab_badge)
        menuButton = findViewById(R.id.menu_button)

        // Signing out (or a second 401) flips the auth state; swap the root then.
        observeAuthState(
            (application as SelvanApplication).authSession,
            signedOut = AuthDestination.Login,
            signedIn = AuthDestination.Stay,
        )

        findViewById<ComposeView>(R.id.bottom_nav).apply {
            setViewCompositionStrategy(ViewCompositionStrategy.DisposeOnViewTreeLifecycleDestroyed)
            setContent {
                AppTabBar(
                    state = tabBarState,
                    tabs = mainTabs,
                    onTabSelected = ::selectTab,
                    onTabReselected = ::popTabToRoot,
                    onKeyboardVisibleChanged = { visible -> updateState { copy(keyboardVisible = visible) } },
                )
            }
        }

        findViewById<ComposeView>(R.id.menu_button).apply {
            setViewCompositionStrategy(ViewCompositionStrategy.DisposeOnViewTreeLifecycleDestroyed)
            setContent { GlobalMenuButton(onSelect = ::onMenuItemSelected) }
        }

        selectTab(DASHBOARD_TAB_INDEX)

        val badge = (application as SelvanApplication).notificationBadge
        lifecycleScope.launch {
            repeatOnLifecycle(Lifecycle.State.STARTED) {
                badge.onAppForeground()
                badge.count.collect { count -> updateState { copy(dashboardBadge = count) } }
            }
        }

        val dao = RecordingDatabase.get(this).recordingDao()
        lifecycleScope.launch {
            repeatOnLifecycle(Lifecycle.State.STARTED) {
                launch {
                    dao.stoppedSessions().collect { sessions ->
                        updateState { copy(unsentCount = sessions.size) }
                    }
                }
                launch {
                    dao.hasActiveSession().collect { active ->
                        updateState { copy(recordingInProgress = active) }
                    }
                }
            }
        }
    }

    /** A native screen asked for a Hotwire page (e.g. the gear page): route it in the current tab. */
    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        intent.getStringExtra(EXTRA_ROUTE_URL)?.let { delegate.currentNavigator?.route(it) }
    }

    override fun navigatorConfigurations() = mainTabs.navigatorConfigurations

    override fun onNavigatorReady(navigator: Navigator) {
        super.onNavigatorReady(navigator)
        // The FAB and the tab bar float in the Activity's root layout, so a modal
        // destination (e.g. a "/new" form) would otherwise overlap them. Watch each
        // tab navigator's destination changes and hide both while a modal shows.
        navigator.host.navController.addOnDestinationChangedListener(modalVisibilityListener)
    }

    private val modalVisibilityListener =
        NavController.OnDestinationChangedListener { controller, _, arguments ->
            // Only react to the active tab's navigator.
            if (delegate.currentNavigator?.host?.navController != controller) {
                return@OnDestinationChangedListener
            }
            updateState { copy(modalShowing = isModal(arguments), atTabRoot = controller.previousBackStackEntry == null) }
        }

    private fun onMenuItemSelected(item: GlobalMenuItem) {
        val app = application as SelvanApplication
        GlobalMenu.select(
            item,
            router = { path -> delegate.currentNavigator?.route(BuildConfig.BASE_URL + path) },
            signOut = { lifecycleScope.launch { app.authSession.signOut() } },
        )
    }

    /** The typed accessor is library-internal; read the raw argument the path config sets for modals. */
    private fun isModal(arguments: Bundle?) =
        arguments?.getString("presentation-context").equals("modal", ignoreCase = true)

    private fun updateState(transform: TabBarState.() -> TabBarState) {
        tabBarState = tabBarState.transform()
        renderFab()
    }

    /** Show the tab at [index]: only its navigator host is visible, and it becomes the current navigator. */
    private fun selectTab(index: Int) {
        val tab = mainTabs[index.coerceIn(0, mainTabs.lastIndex)]
        delegate.setCurrentNavigator(tab.configuration)
        mainTabs.forEach {
            findViewById<View>(it.configuration.navigatorHostId)?.isVisible = it == tab
        }
        // A modal belongs to the tab it was opened on, so read the new tab's own state.
        val destination = delegate.currentNavigator?.host?.navController?.currentBackStackEntry
        val atRoot = delegate.currentNavigator?.host?.navController?.previousBackStackEntry == null
        updateState {
            copy(selectedTab = tab.configuration.name, modalShowing = isModal(destination?.arguments), atTabRoot = atRoot)
        }
        TabEvents.selected(tab.configuration.name)
    }

    /** Tapping the selected tab again pops its stack back to the root. */
    private fun popTabToRoot(index: Int) {
        val tab = mainTabs[index]
        delegate.findNavigatorHost(tab.configuration.navigatorHostId)?.navigator?.clearAll()
        TabEvents.reselected(tab.configuration.name)
        TabReselections.publish(tab.configuration.name)
    }

    /**
     * Point the FAB's icon, label and tap action at whatever the selected tab
     * needs, and its badge at the unsent recordings.
     */
    private fun renderFab() {
        val state = tabBarState
        recordFab.isVisible = state.fabVisible
        menuButton.isVisible = state.menuVisible
        when (state.fabMode) {
            FabMode.RecordInProgress -> configureFab(
                R.drawable.ic_record,
                R.string.record_in_progress,
                R.color.brand_error,
                R.color.brand_on_error,
            ) { openRecording() }
            FabMode.NewActivity -> configureFab(R.drawable.ic_add, R.string.new_activity) {
                // The plain upload form, never the review of a recording parked by
                // an earlier Arrêter whose page failed to load.
                RecordingHandoff.pending = null
                delegate.currentNavigator?.route("${BuildConfig.BASE_URL}/activities/new")
            }
            FabMode.NewRoute -> configureFab(R.drawable.ic_add, R.string.new_route) {
                delegate.currentNavigator?.route("${BuildConfig.BASE_URL}/planned_routes/new")
            }
            FabMode.Record -> configureFab(R.drawable.ic_record, R.string.record) { openRecording() }
        }
        val badge = state.badgeCount
        unsentBadge.isVisible = badge > 0
        unsentBadge.text = badge.toString()
        unsentBadge.contentDescription =
            resources.getQuantityString(R.plurals.recording_unsent_count, badge, badge)
    }

    private fun openRecording() {
        recordLauncher.launch(Intent(this, RecordingActivity::class.java))
    }

    private fun configureFab(
        iconResId: Int,
        contentDescriptionResId: Int,
        backgroundColorResId: Int = R.color.brand_primary,
        iconColorResId: Int = R.color.brand_on_primary,
        onClick: () -> Unit,
    ) {
        recordFab.setImageResource(iconResId)
        recordFab.contentDescription = getString(contentDescriptionResId)
        recordFab.backgroundTintList = ColorStateList.valueOf(ContextCompat.getColor(this, backgroundColorResId))
        recordFab.imageTintList = ColorStateList.valueOf(ContextCompat.getColor(this, iconColorResId))
        recordFab.setOnClickListener { onClick() }
    }

    fun showDashboard() {
        selectTab(DASHBOARD_TAB_INDEX)
        delegate.findNavigatorHost(R.id.dashboard_navigator_host)
            ?.navigator?.session?.webView?.scrollTo(0, 0)
    }

    /**
     * Switch to the [tabName] tab and route its navigator to [url]. Backs
     * cross-tab routing ([TabRouteDecisionHandler]): a link whose section is
     * owned by another tab lands in that tab's stack instead of the current one.
     */
    fun routeInTab(tabName: String, url: String) {
        val index = tabIndex(tabName) ?: return
        val hostId = tabNavigatorHostId(tabName) ?: return
        selectTab(index)
        val host = delegate.findNavigatorHost(hostId) ?: return
        // Post so the tab's navigator is ready when it was never opened before.
        host.view?.post { host.navigator?.route(url) }
    }

    companion object {
        const val EXTRA_ROUTE_URL = "route_url"
        private const val DASHBOARD_TAB_INDEX = 0
    }
}
