package fr.armandmgt.selvan.bridge

import android.util.Log
import dev.hotwire.core.bridge.BridgeComponent
import dev.hotwire.core.bridge.BridgeDelegate
import dev.hotwire.core.bridge.Message
import dev.hotwire.navigation.destinations.HotwireDestination
import fr.armandmgt.selvan.SelvanApplication
import kotlinx.serialization.Serializable

/**
 * Mirrors the web "sorties à nommer" bell count onto the Tableau de bord tab's
 * badge. It draws nothing in the toolbar.
 */
class NotificationCountComponent(
    name: String,
    private val delegate: BridgeDelegate<HotwireDestination>
) : BridgeComponent<HotwireDestination>(name, delegate) {

    override fun onReceive(message: Message) {
        when (message.event) {
            "connect" -> handleConnect(message)
            "disconnect" -> Unit
            else -> Log.w("NotificationCountComponent", "Unknown event: ${message.event}")
        }
    }

    private fun handleConnect(message: Message) {
        val data = message.data<MessageData>() ?: return
        (delegate.destination.fragment.activity?.application as? SelvanApplication)
            ?.notificationBadge?.set(data.count)
    }

    @Serializable
    data class MessageData(val count: Int)
}
