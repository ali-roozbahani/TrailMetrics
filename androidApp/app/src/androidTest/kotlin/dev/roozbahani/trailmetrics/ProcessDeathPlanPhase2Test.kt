package dev.roozbahani.trailmetrics

import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.uiautomator.By
import androidx.test.uiautomator.UiObject2
import androidx.test.uiautomator.Until
import dev.roozbahani.trailmetrics.domain.model.ActivityType
import kotlinx.coroutines.runBlocking
import org.junit.After
import org.junit.Test
import org.junit.runner.RunWith
import kotlin.test.assertEquals
import kotlin.test.assertNotNull

/**
 * Phase 2 of the Route plan's process-death test, run in a new process after the host's `am force-stop`
 * ([ProcessDeathPlanPhase1Test] ran before): the Route screen shows the plan that Start Tracking left in the
 * Room database. The map's pins are not nodes of the accessibility tree, so the plan is shown by the panel that
 * only a restored route has (Reset route, Start Tracking) and by the selected activity type, and the stored
 * pins and route are asserted from the database.
 */
@HostDrivenPhase
@RunWith(AndroidJUnit4::class)
class ProcessDeathPlanPhase2Test {

    private val plan = ProcessDeathPlan()

    @After
    fun clearWhatPhase1Seeded() {
        runBlocking { plan.manager.discardLiveOrStored() }
        plan.clearPlan()
        plan.device.pressHome()
    }

    /** The label's own node is not the segment: the selected state is on the node of the button around it. */
    private fun isSelected(type: ActivityType): Boolean {
        var node: UiObject2? = plan.device.findObject(By.text(type.name))
        assertNotNull(node, "the activity type $type is not shown")
        while (node != null) {
            if (node.isChecked || node.isSelected) return true
            node = node.parent
        }
        return false
    }

    @Test
    fun theRoutePlanSurvivesStartTrackingAndTheDeathOfTheProcess() {
        plan.grantPermissions()
        plan.launchApp()

        val device = plan.device
        assertNotNull(
            device.wait(Until.findObject(By.text("Start Tracking")), ProcessDeathPlan.WAIT_MS),
            "the Route screen shows no plan after the process died (no Start Tracking button)"
        )
        assertNotNull(device.findObject(By.text("Reset route")), "the Route screen shows no Reset route button")
        assertEquals(true, isSelected(ProcessDeathPlan.ACTIVITY_TYPE), "the planned activity type is not selected")
        assertEquals(
            false,
            isSelected(ActivityType.Running),
            "the default activity type is selected, not the planned one"
        )

        val stored = runBlocking { plan.draftStore.load() }
        assertEquals(
            ProcessDeathPlan.PLAN,
            stored,
            "the stored plan (start, pins, route, activity type) is not the planned one"
        )
    }
}
