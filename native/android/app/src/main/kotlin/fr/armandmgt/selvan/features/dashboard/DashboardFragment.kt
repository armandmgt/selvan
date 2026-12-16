package fr.armandmgt.selvan.features.dashboard

import android.app.Application
import android.os.Bundle
import android.view.LayoutInflater
import android.view.View
import android.view.ViewGroup
import androidx.compose.ui.platform.ComposeView
import androidx.compose.ui.platform.ViewCompositionStrategy
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.fragment.app.viewModels
import androidx.lifecycle.AndroidViewModel
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.lifecycleScope
import androidx.lifecycle.repeatOnLifecycle
import androidx.lifecycle.viewModelScope
import dev.hotwire.navigation.destinations.HotwireDestinationDeepLink
import dev.hotwire.navigation.fragments.HotwireFragment
import fr.armandmgt.selvan.BuildConfig
import fr.armandmgt.selvan.SelvanApplication
import fr.armandmgt.selvan.features.activities.NativeRouter
import fr.armandmgt.selvan.main.TabBarState
import fr.armandmgt.selvan.ui.theme.SelvanTheme
import kotlinx.coroutines.launch

class DashboardViewModel(app: Application) : AndroidViewModel(app) {
    val model = DashboardModel(
        api = (app as SelvanApplication).dashboardApi,
        badge = app.notificationBadge,
        scope = viewModelScope,
    )
}

/**
 * The Tableau de bord tab root, native. Presented through the Hotwire navigator
 * like any destination (ADR 0007): `/` maps here only where the path
 * configuration says so (Debug builds, see [DebugSwitches]).
 */
@HotwireDestinationDeepLink(uri = "hotwire://fragment/native_dashboard")
class DashboardFragment : HotwireFragment() {
    private val viewModel by viewModels<DashboardViewModel>()
    private val model get() = viewModel.model

    override fun onCreateView(inflater: LayoutInflater, container: ViewGroup?, savedInstanceState: Bundle?): View =
        ComposeView(requireContext()).apply {
            setViewCompositionStrategy(ViewCompositionStrategy.DisposeOnViewTreeLifecycleDestroyed)
            setContent {
                val state by model.state.collectAsState()
                val router = NativeRouter { path -> navigator.route(BuildConfig.BASE_URL + path) }
                SelvanTheme {
                    DashboardScreen(
                        state = state,
                        actions = DashboardActions(
                            onSelectPeriod = model::selectPeriod,
                            onDraftChanged = model::onDraftChanged,
                            onSaveName = model::saveName,
                            onRefresh = model::onPullToRefresh,
                            route = router::route,
                        ),
                    )
                }
            }
        }

    override fun onViewCreated(view: View, savedInstanceState: Bundle?) {
        super.onViewCreated(view, savedInstanceState)

        // A tab switch only hides the navigator host (this fragment stays RESUMED),
        // so visibility is the host being shown *and* the fragment resumed.
        val sync = { model.setVisible(isResumed && view.isShown) }
        val listener = android.view.ViewTreeObserver.OnGlobalLayoutListener { sync() }
        view.viewTreeObserver.addOnGlobalLayoutListener(listener)

        viewLifecycleOwner.lifecycleScope.launch {
            viewLifecycleOwner.lifecycle.repeatOnLifecycle(Lifecycle.State.RESUMED) {
                sync()
                try {
                    TabReselections.events.collect { tab ->
                        if (tab == TabBarState.DASHBOARD_TAB) model.onTabReselected()
                    }
                } finally {
                    model.setVisible(false)
                }
            }
        }
    }
}
