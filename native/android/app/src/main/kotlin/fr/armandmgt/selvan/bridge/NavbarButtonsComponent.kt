package fr.armandmgt.selvan.bridge

import android.util.Log
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import androidx.appcompat.widget.Toolbar
import com.google.android.material.button.MaterialButton
import dev.hotwire.core.bridge.BridgeComponent
import dev.hotwire.core.bridge.BridgeDelegate
import dev.hotwire.core.bridge.Message
import dev.hotwire.navigation.destinations.HotwireDestination
import kotlinx.serialization.Serializable

/**
 * Draws a screen's own action (a single item whose `style == "primary"`) as a
 * filled MaterialButton in the toolbar. Tapping replies the item index so the
 * web controller clicks the matching link/form. The global menu is not drawn
 * here: it is the app's "⋯" on the tab roots ([fr.armandmgt.selvan.main.GlobalMenu]).
 */
class NavbarButtonsComponent(
    name: String,
    private val delegate: BridgeDelegate<HotwireDestination>
) : BridgeComponent<HotwireDestination>(name, delegate) {

    private val toolbar: Toolbar?
        get() = delegate.destination.toolbarForNavigation()

    private var primaryButton: View? = null

    override fun onReceive(message: Message) {
        when (message.event) {
            "connect" -> handleConnect(message)
            "disconnect" -> removeItems()
            else -> Log.w("NavbarButtonsComponent", "Unknown event: ${message.event}")
        }
    }

    private fun handleConnect(message: Message) {
        val data = message.data<MessageData>() ?: return
        val toolbar = toolbar ?: return

        removeItems()

        // The global menu is app-drawn on the tab roots; only a screen's own action is drawn here.
        ownAction(data.items)?.let { installPrimaryButton(it, toolbar) }
    }

    private fun installPrimaryButton(item: Item, toolbar: Toolbar) {
        val context = toolbar.context
        val density = context.resources.displayMetrics.density
        val button = MaterialButton(context, null, com.google.android.material.R.attr.materialButtonStyle).apply {
            text = item.title
            minHeight = 0
            minimumHeight = 0
            insetTop = 0
            insetBottom = 0
            val pad = (density * 16).toInt()
            setPadding(pad, paddingTop, pad, paddingBottom)
            setOnClickListener { replyTo("connect", SelectionData(0)) }
        }
        val params = Toolbar.LayoutParams(
            ViewGroup.LayoutParams.WRAP_CONTENT,
            ViewGroup.LayoutParams.WRAP_CONTENT,
            Gravity.END or Gravity.CENTER_VERTICAL
        ).apply {
            marginEnd = (density * 8).toInt()
        }
        toolbar.addView(button, params)
        primaryButton = button
    }

    private fun removeItems() {
        primaryButton?.let { toolbar?.removeView(it) }
        primaryButton = null
    }

    companion object {
        /**
         * The one action a screen sends for itself: a single `primary` item.
         * Menu-style item lists (the web navbar's global menu) are ignored, the
         * "⋯" on the tab roots replaces them.
         */
        fun ownAction(items: List<Item>): Item? = items.singleOrNull()?.takeIf { it.style == "primary" }
    }

    @Serializable
    data class MessageData(val items: List<Item>)

    @Serializable
    data class Item(
        val title: String,
        val iosImage: String? = null,
        val androidImage: String? = null,
        val style: String? = null
    )

    @Serializable
    data class SelectionData(val index: Int)
}
