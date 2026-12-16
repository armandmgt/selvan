package fr.armandmgt.selvan.bridge

import androidx.lifecycle.lifecycleScope
import dev.hotwire.core.bridge.BridgeComponent
import dev.hotwire.core.bridge.BridgeDelegate
import dev.hotwire.core.bridge.Message
import dev.hotwire.navigation.destinations.HotwireDestination
import fr.armandmgt.selvan.SelvanApplication
import fr.armandmgt.selvan.main.LoginActivity
import kotlinx.coroutines.launch

/**
 * Mounted by the Rails `sessions/_meta` partial whenever the layout renders
 * for an authenticated user. Receiving the "connect" message here is the
 * native shell's signal that the current page is past the auth wall. While
 * we are still in [LoginActivity], swap the webview cookie for a bearer token;
 * once it is stored, [LoginActivity] observes the auth state and hands the
 * user off to the tabs.
 */
class AuthenticationComponent(
    name: String,
    private val delegate: BridgeDelegate<HotwireDestination>
) : BridgeComponent<HotwireDestination>(name, delegate) {

    override fun onReceive(message: Message) {
        if (message.event != "connect") return
        val activity = delegate.destination.fragment.activity as? LoginActivity ?: return
        val authSession = (activity.application as SelvanApplication).authSession
        activity.lifecycleScope.launch { authSession.signIn() }
    }
}
