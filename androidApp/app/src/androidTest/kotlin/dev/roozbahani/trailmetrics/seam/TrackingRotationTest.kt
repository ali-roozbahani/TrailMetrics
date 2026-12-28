package dev.roozbahani.trailmetrics.seam

import android.Manifest
import android.app.Activity
import android.content.res.Configuration
import android.view.View
import android.view.ViewGroup
import androidx.compose.ui.platform.ViewRootForTest
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.semantics.getAllSemanticsNodes
import androidx.compose.ui.semantics.getOrNull
import androidx.core.view.ViewCompat
import androidx.core.view.WindowInsetsCompat
import androidx.test.core.app.ActivityScenario
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import androidx.test.uiautomator.By
import androidx.test.uiautomator.BySelector
import androidx.test.uiautomator.UiDevice
import androidx.test.uiautomator.UiObject2
import androidx.test.uiautomator.Until
import dev.roozbahani.trailmetrics.LiveSessionRule
import dev.roozbahani.trailmetrics.MainActivity
import dev.roozbahani.trailmetrics.domain.model.UserProfile
import dev.roozbahani.trailmetrics.domain.repository.UserProfileRepository
import dev.roozbahani.trailmetrics.domain.tracking.TrackingSessionManager
import kotlinx.coroutines.runBlocking
import org.junit.After
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.koin.core.context.GlobalContext
import org.koin.core.context.loadKoinModules
import org.koin.dsl.module
import kotlin.math.roundToInt
import kotlin.test.assertEquals
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.fail

/**
 * Only Tracking turns with the phone, and in landscape it has no status bar (design/tracking/spec.md, "Layout"). Not
 * provable on the JVM: the system decides whether the screen turns, creates the Activity again, and shows the bar that
 * the window in front asks for, which with the stop sheet open is the sheet's own.
 */
@RunWith(AndroidJUnit4::class)
class TrackingRotationTest {

    @get:Rule
    val fakeEdges = FakeEdgesRule()

    private val instrumentation = InstrumentationRegistry.getInstrumentation()
    private val device: UiDevice = UiDevice.getInstance(instrumentation)
    private val packageName: String = instrumentation.targetContext.packageName

    /** Without a weight Start opens the profile first. */
    @Before
    fun saveProfile() = loadKoinModules(module { single<UserProfileRepository> { SavedProfile() } })

    @After
    fun endSessionAndSystemBack() {
        try {
            // Its service must not outlive the fakes it runs on.
            runBlocking { GlobalContext.get().get<TrackingSessionManager>().discard() }
        } finally {
            device.setOrientationNatural()
            device.unfreezeRotation()
            device.executeShellCommand("wm size reset")
            setFontScale(1f)
        }
    }

    @Test
    fun onlyTrackingTurnsAndItsLandscapeHasNoStatusBar() = launched { app ->
        device.setOrientationLandscape()
        assertStaysPortrait(app)

        // The phone is not turned again: Tracking follows how it is held.
        waitFor(By.text("Start").enabled(true), "Route offers no Start after the turn").click()
        app.waitForWindow("Tracking", LANDSCAPE)

        waitFor(By.text("Stop"), "no Stop").click()
        waitFor(By.text("Stop tracking?"), "no stop sheet")
        app.waitForWindow("the stop sheet", LANDSCAPE)

        waitFor(By.text("Discard"), "no Discard in the sheet").click()
        waitFor(By.text("Discard this recording?"), "no discard question")
        app.waitForWindow("the discard question", LANDSCAPE)

        // The question's own button is the last of the two, above the sheet's.
        confirmDiscard()
        waitFor(By.text("Running"), "Route is not shown after the discard")
        app.waitForWindow("Route after Tracking", PORTRAIT)
    }

    /** Not provable on the JVM: the width that the system gives a dialog of its own accord. */
    @Test
    fun atTheLargestTextSizeTheDiscardQuestionShowsAllOfItsTextInLandscape() {
        device.executeShellCommand("wm size $LOW_PHONE")
        setFontScale(LARGEST_FONT_SCALE)
        launched {
            waitFor(By.text("Start").enabled(true), "Route offers no Start").click()
            waitFor(By.text("Stop"), "no Stop")
            device.setOrientationLandscape()
            waitFor(By.text("Stop"), "no Stop after the turn").click()
            waitFor(By.text("Stop tracking?"), "no stop sheet")
            // The sheet scrolls when it is higher than the screen.
            if (!device.hasObject(By.text("Discard"))) {
                val x = device.displayWidth / 2
                device.swipe(x, device.displayHeight * 4 / 5, x, device.displayHeight / 4, SWIPE_STEPS)
            }
            waitFor(By.text("Discard"), "no Discard in the sheet").click()

            val message = waitFor(By.textStartsWith("The recording will be deleted"), "no discard question")

            // Compose calls a scroller scrollable only while something of it is out of sight.
            val scroller = generateSequence(message) { it.parent }.firstOrNull { it.isScrollable }
            assertNull(scroller, "the question is cut: it scrolls, and shows its text at ${message.visibleBounds}")
            confirmDiscard()
            waitFor(By.text("Running"), "Route is not shown after the discard")
        }
    }

    private fun launched(steps: (ActivityScenario<MainActivity>) -> Unit) {
        listOf(
            Manifest.permission.ACCESS_FINE_LOCATION,
            Manifest.permission.ACCESS_COARSE_LOCATION,
            Manifest.permission.POST_NOTIFICATIONS
        ).forEach { instrumentation.uiAutomation.grantRuntimePermission(packageName, it) }
        ActivityScenario.launch(MainActivity::class.java).use { app ->
            waitFor(By.text("Running"), "no activity type Running").click()
            waitFor(By.text("Start").enabled(true), "Route offers no Start")
            steps(app)
        }
    }

    private fun setFontScale(scale: Float) {
        device.executeShellCommand("settings put system font_scale $scale")
        val deadline = System.currentTimeMillis() + LiveSessionRule.WAIT_MS
        while (instrumentation.targetContext.resources.configuration.fontScale != scale) {
            if (System.currentTimeMillis() > deadline) fail("the font scale $scale did not reach the app")
            device.waitForIdle()
        }
    }

    private fun confirmDiscard() {
        val question = waitFor(By.text("Cancel"), "no Cancel in the discard question")
        val inQuestion = generateSequence(question) { it.parent }
            .mapNotNull { it.findObject(By.text("Discard")) }
            .firstOrNull()
        assertNotNull(inQuestion, "no Discard in the discard question").click()
    }

    /** An absence has no event to wait for: the screen is watched for longer than a turn takes. */
    private fun assertStaysPortrait(app: ActivityScenario<MainActivity>) {
        assertEquals("1", device.executeShellCommand("settings get system user_rotation").trim(), "the phone is turned")
        val deadline = System.currentTimeMillis() + TURN_MS
        while (System.currentTimeMillis() < deadline) {
            assertEquals(PORTRAIT, app.window(), "Route, with the phone turned")
            device.waitForIdle()
        }
    }

    private fun ActivityScenario<MainActivity>.waitForWindow(screen: String, expected: Shown) {
        val deadline = System.currentTimeMillis() + LiveSessionRule.WAIT_MS
        var last = window()
        while (last != expected) {
            if (System.currentTimeMillis() > deadline) fail("$screen shows $last, not $expected")
            device.waitForIdle()
            last = window()
        }
    }

    /** What the Activity's window has, also with a sheet or a dialog in front of it. */
    private data class Shown(val isLandscape: Boolean, val isStatusBarShown: Boolean, val cardTopDp: Int?)

    private fun ActivityScenario<MainActivity>.window(): Shown {
        var shown: Shown? = null
        onActivity { activity ->
            val insets = ViewCompat.getRootWindowInsets(activity.window.decorView)
            shown = Shown(
                isLandscape = activity.resources.configuration.orientation == Configuration.ORIENTATION_LANDSCAPE,
                isStatusBarShown = insets?.isVisible(WindowInsetsCompat.Type.statusBars()) == true,
                cardTopDp = activity.cardTopDp()
            )
        }
        return checkNotNull(shown) { "the Activity did not run the block" }
    }

    /** Read in the process: with a sheet in front, UI Automator does not see the screen under it. */
    private fun Activity.cardTopDp(): Int? =
        window.decorView.descendants().filterIsInstance<ViewRootForTest>()
            .flatMap { it.semanticsOwner.getAllSemanticsNodes(mergingEnabled = false) }
            .firstOrNull { it.config.getOrNull(SemanticsProperties.TestTag) == METRICS_CARD_TAG }
            ?.let { (it.boundsInWindow.top / resources.displayMetrics.density).roundToInt() }

    private fun View.descendants(): Sequence<View> = sequence {
        yield(this@descendants)
        if (this@descendants is ViewGroup) {
            for (index in 0 until childCount) yieldAll(getChildAt(index).descendants())
        }
    }

    private fun waitFor(selector: BySelector, message: String): UiObject2 =
        assertNotNull(device.wait(Until.findObject(selector.pkg(packageName)), LiveSessionRule.WAIT_MS), message)

    private class SavedProfile : UserProfileRepository {
        override suspend fun getUserProfile(): UserProfile = UserProfile(weightKg = 70.0)

        override suspend fun saveUserProfile(userProfile: UserProfile) = Unit
    }

    private companion object {
        const val METRICS_CARD_TAG = "tracking_metrics_card"
        const val TURN_MS = 3_000L
        const val LARGEST_FONT_SCALE = 2f
        const val SWIPE_STEPS = 20

        /** 360 by 800 dp at the emulator's 420 dpi, as many phones have. */
        const val LOW_PHONE = "945x2100"
        val PORTRAIT = Shown(isLandscape = false, isStatusBarShown = true, cardTopDp = null)
        val LANDSCAPE = Shown(isLandscape = true, isStatusBarShown = false, cardTopDp = 12)
    }
}
