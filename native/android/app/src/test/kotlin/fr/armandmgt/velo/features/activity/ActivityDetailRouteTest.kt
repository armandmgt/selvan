package fr.armandmgt.velo.features.activity

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

@RunWith(RobolectricTestRunner::class)
class ActivityDetailRouteTest {
    private val native = mapOf<String, Any>("native_screen" to "activity_detail")

    private fun id(location: String, properties: Map<String, Any> = native) =
        ActivityDetailRouteDecisionHandler { properties }.activityId(location)

    @Test
    fun `a detail the path configuration marks native opens the native screen`() {
        assertEquals(42L, id("http://10.0.2.2:3000/activities/42"))
        assertEquals(42L, id("https://velo.armandmgt.fr/activities/42/"))
    }

    @Test
    fun `a detail the path configuration leaves on the web stays there`() {
        assertNull(id("http://10.0.2.2:3000/activities/42", mapOf("uri" to "hotwire://fragment/web")))
    }

    @Test
    fun `only the detail page maps to the native screen`() {
        assertNull(id("http://10.0.2.2:3000/activities"))
        assertNull(id("http://10.0.2.2:3000/activities/new"))
        assertNull(id("http://10.0.2.2:3000/activities/42/edit"))
        assertNull(id("http://10.0.2.2:3000/activities/42/streams"))
    }
}
