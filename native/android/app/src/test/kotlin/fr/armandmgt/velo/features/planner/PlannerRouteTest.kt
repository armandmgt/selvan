package fr.armandmgt.velo.features.planner

import fr.armandmgt.velo.features.planner.PlannerRouteDecisionHandler.Target
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

@RunWith(RobolectricTestRunner::class)
class PlannerRouteTest {
    private val native = mapOf<String, Any>("native_screen" to "planner", "context" to "modal")

    private fun target(location: String, properties: Map<String, Any> = native) =
        PlannerRouteDecisionHandler { properties }.target(location)

    @Test
    fun `new and edit the path configuration marks native open the planner`() {
        assertEquals(Target.New(null), target("http://10.0.2.2:3000/planned_routes/new"))
        assertEquals(Target.New("run"), target("http://10.0.2.2:3000/planned_routes/new?sport=run"))
        assertEquals(Target.Edit(42), target("https://velo.armandmgt.fr/planned_routes/42/edit"))
    }

    @Test
    fun `a planner URL the path configuration leaves on the web stays there`() {
        val web = mapOf<String, Any>("uri" to "hotwire://fragment/web", "context" to "modal")
        assertNull(target("http://10.0.2.2:3000/planned_routes/new", web))
        assertNull(target("http://10.0.2.2:3000/planned_routes/42/edit", web))
    }

    @Test
    fun `nothing else under planned_routes opens the planner`() {
        assertNull(target("http://10.0.2.2:3000/planned_routes"))
        assertNull(target("http://10.0.2.2:3000/planned_routes/42"))
        assertNull(target("http://10.0.2.2:3000/planned_routes/42/edit.json"))
        assertNull(target("http://10.0.2.2:3000/activities/new"))
    }
}
