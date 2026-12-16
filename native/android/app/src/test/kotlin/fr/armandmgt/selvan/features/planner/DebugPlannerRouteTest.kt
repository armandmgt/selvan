package fr.armandmgt.selvan.features.planner

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

@RunWith(RobolectricTestRunner::class)
class DebugPlannerRouteTest {
    private fun target(location: String) = DebugPlannerRouteDecisionHandler.target(location)

    @Test
    fun `new and edit map to the planner, nothing else under planned_routes does`() {
        assertEquals(DebugPlannerRouteDecisionHandler.Target.New(null), target("http://10.0.2.2:3000/planned_routes/new"))
        assertEquals(DebugPlannerRouteDecisionHandler.Target.New("run"), target("http://10.0.2.2:3000/planned_routes/new?sport=run"))
        assertEquals(DebugPlannerRouteDecisionHandler.Target.Edit(42), target("https://selvan.app/planned_routes/42/edit"))
        assertNull(target("http://10.0.2.2:3000/planned_routes"))
        assertNull(target("http://10.0.2.2:3000/planned_routes/42"))
        assertNull(target("http://10.0.2.2:3000/planned_routes/42/edit.json"))
        assertNull(target("http://10.0.2.2:3000/activities/new"))
    }
}
