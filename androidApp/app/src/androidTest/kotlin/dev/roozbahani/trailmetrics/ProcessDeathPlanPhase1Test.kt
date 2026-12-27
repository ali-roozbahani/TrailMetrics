package dev.roozbahani.trailmetrics

import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.uiautomator.By
import androidx.test.uiautomator.Until
import dev.roozbahani.trailmetrics.domain.model.TrackingState
import kotlinx.coroutines.runBlocking
import org.junit.Test
import org.junit.runner.RunWith
import kotlin.test.assertIs
import kotlin.test.assertNotNull

/**
 * Phase 1 of the Route plan's process-death test (`tm-testing`, "Rules for `androidTest`", host-driven exception):
 * seeds a route plan, taps Start and sees the Tracking screen record, with no second tap. It leaves the plan in the
 * Room database on purpose, and no session: a stored one would be offered in place of Route in phase 2. The host then
 * force-stops the app and runs [ProcessDeathPlanPhase2Test]. Run only by `scripts/android-ui-tests.sh`, in that order.
 * Not provable in one process: the claim is about the next process.
 */
@HostDrivenPhase
@RunWith(AndroidJUnit4::class)
class ProcessDeathPlanPhase1Test {

    @Test
    fun startTrackingFromAStoredPlanShowsTheTrackingScreen() {
        val plan = ProcessDeathPlan()
        plan.grantPermissions()
        plan.seed()
        plan.launchApp()

        // The routed panel: Reset and Start (Start alone is Start without a route, which the seeded plan does not
        // show).
        assertNotNull(
            plan.device.wait(Until.findObject(By.text("Reset")), ProcessDeathPlan.WAIT_MS),
            "the Route screen does not show the seeded plan (no Reset button)"
        )
        val start = plan.device.findObject(By.text("Start"))
        assertNotNull(start, "the Route screen does not show the seeded plan (no Start button)")
        start.click()

        // Pause is only on a Tracking screen that records.
        assertNotNull(
            plan.device.wait(Until.findObject(By.pkg(plan.packageName).text("Pause")), ProcessDeathPlan.WAIT_MS),
            "the Tracking screen does not record after Route's Start (no Pause button)"
        )
        assertIs<TrackingState.Tracking>(plan.manager.currentState.value, "the session after Route's Start")

        runBlocking { plan.manager.discard() }
        assertNotNull(
            plan.device.wait(Until.findObject(By.text("Reset")), ProcessDeathPlan.WAIT_MS),
            "the Tracking screen whose session was discarded did not go back to Route"
        )
    }
}
