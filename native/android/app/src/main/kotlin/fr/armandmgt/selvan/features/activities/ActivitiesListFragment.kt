package fr.armandmgt.selvan.features.activities

import android.os.Bundle
import android.view.LayoutInflater
import android.view.View
import android.view.ViewGroup
import androidx.appcompat.widget.Toolbar
import androidx.compose.foundation.layout.Column
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TopAppBar
import androidx.compose.material3.TopAppBarDefaults
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.ComposeView
import androidx.compose.ui.platform.ViewCompositionStrategy
import androidx.compose.ui.res.stringResource
import androidx.fragment.app.viewModels
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.ViewModel
import androidx.lifecycle.ViewModelProvider
import androidx.lifecycle.lifecycleScope
import androidx.lifecycle.repeatOnLifecycle
import androidx.lifecycle.viewModelScope
import dev.hotwire.navigation.destinations.HotwireDestinationDeepLink
import dev.hotwire.navigation.fragments.HotwireFragment
import fr.armandmgt.selvan.BuildConfig
import fr.armandmgt.selvan.R
import fr.armandmgt.selvan.SelvanApplication
import fr.armandmgt.selvan.main.TabBarState
import fr.armandmgt.selvan.ui.theme.SelvanTheme
import kotlinx.coroutines.launch

/** Keeps the loaded rows across rotation; the router is re-pointed at each fragment instance. */
class ActivitiesListViewModel(api: ActivitiesApi) : ViewModel() {
    var router: UrlRouter? = null

    val model = ActivitiesListModel(
        api = api,
        router = { url -> router?.route(url) },
        scope = viewModelScope,
        baseUrl = BuildConfig.BASE_URL,
    )
}

/**
 * The native Activités tab root (`hotwire://fragment/activities_list`), where
 * the path configuration (`android_v2` on) maps `/activities` to it.
 */
@HotwireDestinationDeepLink(uri = "hotwire://fragment/activities_list")
class ActivitiesListFragment : HotwireFragment() {
    private val viewModel: ActivitiesListViewModel by viewModels {
        object : ViewModelProvider.Factory {
            @Suppress("UNCHECKED_CAST")
            override fun <T : ViewModel> create(modelClass: Class<T>): T {
                val auth = (requireActivity().application as SelvanApplication).authSession
                return ActivitiesListViewModel(OkHttpActivitiesApi(auth.client, BuildConfig.BASE_URL)) as T
            }
        }
    }

    override fun onCreateView(inflater: LayoutInflater, container: ViewGroup?, savedInstanceState: Bundle?): View =
        ComposeView(requireContext()).apply {
            setViewCompositionStrategy(ViewCompositionStrategy.DisposeOnViewTreeLifecycleDestroyed)
            setContent {
                SelvanTheme {
                    Column {
                        ActivitiesTopBar()
                        ActivitiesListScreen(viewModel.model, Modifier.weight(1f))
                    }
                }
            }
        }

    override fun onViewCreated(view: View, savedInstanceState: Bundle?) {
        super.onViewCreated(view, savedInstanceState)
        viewModel.router = UrlRouter { url -> navigator.route(url) }

        // A tab switch toggles the navigator host's visibility without touching
        // the fragment lifecycle, so the tab host tells us about it.
        viewLifecycleOwner.lifecycleScope.launch {
            viewLifecycleOwner.repeatOnLifecycle(Lifecycle.State.STARTED) {
                TabEvents.events.collect { event ->
                    if (event.tab != TabBarState.ACTIVITIES_TAB || !view.isShown) return@collect
                    when (event) {
                        is TabEvent.Selected -> viewModel.model.onAppeared()
                        is TabEvent.Reselected -> viewModel.model.onTabReselected()
                    }
                }
            }
        }
    }

    // Covers the first show, back from a pushed screen, a modal being dismissed
    // and the app returning to the foreground; a hidden tab doesn't count.
    override fun onStart() {
        super.onStart()
        view?.post { if (view?.isShown == true) viewModel.model.onAppeared() }
    }

    override fun onDestroyView() {
        viewModel.router = null
        super.onDestroyView()
    }

    override fun toolbarForNavigation(): Toolbar? = null
}

/** Stands in for the toolbar web pages get: it clears the status bar and leaves room for the "⋯" menu. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun ActivitiesTopBar() {
    TopAppBar(
        title = { Text(stringResource(R.string.activities_title)) },
        colors = TopAppBarDefaults.topAppBarColors(containerColor = MaterialTheme.colorScheme.background),
    )
}
