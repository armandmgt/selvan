package fr.armandmgt.selvan.bridge

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class NavbarItemsTest {
    private val menuItem = NavbarButtonsComponent.Item(title = "Profil")
    private val primary = NavbarButtonsComponent.Item(title = "Enregistrer", style = "primary")

    @Test
    fun `a screen's own primary action is drawn`() {
        assertEquals(primary, NavbarButtonsComponent.ownAction(listOf(primary)))
    }

    @Test
    fun `the web's global menu items are no longer drawn`() {
        assertNull(NavbarButtonsComponent.ownAction(listOf(menuItem, menuItem)))
        assertNull(NavbarButtonsComponent.ownAction(emptyList()))
    }
}
