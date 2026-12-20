package app.selvan.main

import org.junit.Assert.assertEquals
import org.junit.Test
import java.net.URL

class MainTabsTest {
    @Test
    fun `each tab starts on the path the path configuration matches`() {
        assertEquals(
            listOf("/", "/activities", "/planned_routes"),
            mainTabs.map { URL(it.configuration.startLocation).path },
        )
    }
}
