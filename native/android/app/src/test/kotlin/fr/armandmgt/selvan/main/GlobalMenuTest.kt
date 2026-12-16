package fr.armandmgt.selvan.main

import fr.armandmgt.selvan.features.activities.NativeRouter
import org.junit.Assert.assertEquals
import org.junit.Test

class GlobalMenuTest {
    private val routed = mutableListOf<String>()
    private var signOuts = 0
    private val router = NativeRouter { routed += it }

    private fun select(item: GlobalMenuItem) = GlobalMenu.select(item, router) { signOuts++ }

    @Test
    fun `the menu lists the app's destinations in order`() {
        assertEquals(
            listOf("Profil", "Forme", "Records", "Heatmap", "Matériel", "Intégrations", "Se déconnecter"),
            GlobalMenuItem.entries.map { it.label },
        )
    }

    @Test
    fun `each item routes its URL through the router`() {
        val expected = mapOf(
            GlobalMenuItem.Profile to "/user",
            GlobalMenuItem.Forme to "/forme",
            GlobalMenuItem.Records to "/records",
            GlobalMenuItem.Heatmap to "/heatmap",
            GlobalMenuItem.Gear to "/gears",
            GlobalMenuItem.Integrations to "/igpsport_connection/edit",
        )
        expected.forEach { (item, path) ->
            routed.clear()
            select(item)
            assertEquals("route for ${item.label}", listOf(path), routed)
        }
        assertEquals(0, signOuts)
    }

    @Test
    fun `signing out routes nothing and signs out once`() {
        select(GlobalMenuItem.SignOut)

        assertEquals(emptyList<String>(), routed)
        assertEquals(1, signOuts)
    }
}
