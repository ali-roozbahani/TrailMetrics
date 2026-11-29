package dev.roozbahani.trailmetrics

import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.uiautomator.By
import androidx.test.uiautomator.Until
import org.junit.Test
import org.junit.runner.RunWith
import kotlin.test.assertNotNull

/**
 * Phase 1 of the Route plan's process-death test (`tm-testing`, "Rules for `androidTest`", host-driven exception):
 * seeds a route plan, taps Start Tracking and sees the Tracking screen. It leaves the plan in the Room database on
 * purpose; the host then force-stops the app and runs [ProcessDeathPlanPhase2Test]. Run only by
 * `scripts/android-ui-tests.sh`, in that order. Not provable in one process: the claim is about the next process.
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

        val start = plan.device.wait(Until.findObject(By.text("Start Tracking")), ProcessDeathPlan.WAIT_MS)
        assertNotNull(start, "the Route screen does not show the seeded plan (no Start Tracking button)")
        start.click()

        assertNotNull(
            plan.device.wait(Until.findObject(By.pkg(plan.packageName).text("Start")), ProcessDeathPlan.WAIT_MS),
            "the Tracking screen (its Start button) is not shown after Start Tracking"
        )
    }
}
