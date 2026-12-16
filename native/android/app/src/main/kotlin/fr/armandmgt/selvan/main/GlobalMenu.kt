package fr.armandmgt.selvan.main

import fr.armandmgt.selvan.features.activities.NativeRouter

/**
 * The global menu behind the app-drawn "⋯" on the three tab roots. Its items
 * are coded here, not sent by web pages over the bridge. Each routes its URL
 * through the injected [NativeRouter] (ADR 0007), except [SignOut].
 */
enum class GlobalMenuItem(val label: String, val path: String?) {
    Profile("Profil", "/user"),
    Forme("Forme", "/forme"),
    Records("Records", "/records"),
    Heatmap("Heatmap", "/heatmap"),
    Gear("Matériel", "/gears"),
    Integrations("Intégrations", "/igpsport_connection/edit"),

    /** Not a page: ends the session. */
    SignOut("Se déconnecter", null),
}

object GlobalMenu {
    fun select(item: GlobalMenuItem, router: NativeRouter, signOut: () -> Unit) {
        val path = item.path
        if (path == null) signOut() else router.route(path)
    }
}
