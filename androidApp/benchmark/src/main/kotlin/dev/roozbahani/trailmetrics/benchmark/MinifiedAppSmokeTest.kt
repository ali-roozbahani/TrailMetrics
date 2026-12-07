package dev.roozbahani.trailmetrics.benchmark

import android.content.Intent
import android.os.ParcelFileDescriptor
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import androidx.test.uiautomator.By
import androidx.test.uiautomator.BySelector
import androidx.test.uiautomator.UiDevice
import androidx.test.uiautomator.UiObject2
import androidx.test.uiautomator.Until
import org.junit.After
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import java.util.concurrent.atomic.AtomicReference
import kotlin.test.assertNotNull

/**
 * The minified app works: R8 and its keep rules leave every class the app needs at run time. Robolectric and the
 * app's own androidTest run unminified classes, so only the minified APK itself can show it. This runs the app's
 * `benchmark` build type, which is `release` (R8 on, the same keep rules) signed with the debug key, as a black box:
 * the start (Application, Koin, the navigation graph with the serialized arguments of every route, the `ActivityType`
 * enum of Tracking included), Route with the current location, History from Room, and the bottom bar back. A keep
 * rule removed that the app needs makes one of the waits fail, mostly because the process crashed (the message then
 * names the foreground package): without the `ActivityType` rule the app crashed at start.
 *
 * Location comes from the shell's test providers. Tracking is reached only through a generated route, which needs the
 * directions API (network, paid), so a session, its save and Details are left to the owner's manual smoke run of the
 * signed build (docs/release/android-release-build.md).
 * Not a benchmark: the gate's Android UI step runs this class alone (`scripts/android-ui-tests.sh`).
 * (Names are camelCase: backtick names do not dex at minSdk 26.)
 */
@RunWith(AndroidJUnit4::class)
class MinifiedAppSmokeTest {

    private val instrumentation = InstrumentationRegistry.getInstrumentation()
    private val device = UiDevice.getInstance(instrumentation)

    @Before
    fun startFromAFreshInstall() {
        runSetupCommand("am force-stop $TARGET_PACKAGE")
        // No stored session, no history and no permission: the run starts from the state of a new install.
        runSetupCommand("pm clear $TARGET_PACKAGE")
        PERMISSIONS.forEach { runSetupCommand("pm grant $TARGET_PACKAGE $it") }
        // The shell user (uid 2000) may not mock locations until its app op is allowed.
        runSetupCommand("cmd appops set --uid 2000 MOCK_LOCATION allow")
        PROVIDERS.forEach {
            runSetupCommand("cmd location providers add-test-provider $it")
            runSetupCommand("cmd location providers set-test-provider-enabled $it true")
        }
        sendFix(START)
    }

    @After
    fun removeTestProviders() {
        PROVIDERS.forEach { shell("cmd location providers remove-test-provider $it") }
        shell("am force-stop $TARGET_PACKAGE")
    }

    @Test
    fun theMinifiedAppStartsAndOpensRouteAndHistory() {
        launchApp()

        // Route: built with the navigation graph, which resolves every route's arguments at start (the ActivityType
        // of Tracking included), Koin's graph and the current location from the test provider.
        waitFor(By.text("Generate Route"), "Route did not open")

        // History: the activities list from Room, empty after the fresh start.
        waitFor(By.text("History"), "the tabs are not shown").click()
        waitFor(By.text("No Activities yet"), "History did not open")

        // And back: the bottom bar's navigation restores Route.
        waitFor(By.text("Route"), "the Route tab is not shown").click()
        waitFor(By.text("Generate Route"), "Route did not open again")
    }

    private fun launchApp() {
        val context = instrumentation.context
        val intent = checkNotNull(context.packageManager.getLaunchIntentForPackage(TARGET_PACKAGE)) {
            "$TARGET_PACKAGE is not installed"
        }.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TASK)
        context.startActivity(intent)
        waitFor(By.pkg(TARGET_PACKAGE).depth(0), "the app never came to the front")
    }

    /** A bounded wait for a node of the app; the message names what the screen showed instead. */
    private fun waitFor(selector: BySelector, message: String): UiObject2 = assertNotNull(
        device.wait(Until.findObject(selector), WAIT_MS),
        "$message (foreground package ${device.currentPackageName})"
    )

    /**
     * A command the test needs (the setup, a location fix): one that did not end in time fails the test here, with its
     * own name, not at a later wait.
     */
    private fun runSetupCommand(command: String) {
        val output = shell(command)
        check(!output.startsWith(TIMEOUT_PREFIX)) { "the setup command did not end in time: $command" }
    }

    private fun sendFix(point: Pair<Double, Double>) {
        PROVIDERS.forEach {
            runSetupCommand(
                "cmd location providers set-test-provider-location $it " +
                    "--location ${point.first},${point.second} --accuracy 5"
            )
        }
    }

    // executeShellCommandRwe returns [stdout (read), stdin (write), stderr (read)]. Read on a thread that is given up
    // after SHELL_TIMEOUT_MS, so a command that never ends fails the test instead of hanging it.
    private fun shell(command: String): String {
        val streams = instrumentation.uiAutomation.executeShellCommandRwe(command)
        streams[1].close()
        // Written by the reader thread, read here after the join, which may time out first.
        val output = AtomicReference("$TIMEOUT_PREFIX $command>")
        val reader = Thread {
            output.set(
                listOf(streams[0], streams[2]).joinToString("") { fd ->
                    ParcelFileDescriptor.AutoCloseInputStream(fd).use { it.readBytes().decodeToString() }
                }.trim()
            )
        }.apply { isDaemon = true; start() }
        reader.join(SHELL_TIMEOUT_MS)
        return output.get()
    }

    private companion object {
        const val TARGET_PACKAGE = "dev.roozbahani.trailmetrics"
        const val WAIT_MS = 15_000L
        const val SHELL_TIMEOUT_MS = 5_000L
        const val TIMEOUT_PREFIX = "<timeout:"
        val PROVIDERS = listOf("gps", "fused")
        val PERMISSIONS = listOf(
            "android.permission.ACCESS_FINE_LOCATION",
            "android.permission.ACCESS_COARSE_LOCATION",
            "android.permission.POST_NOTIFICATIONS",
        )
        val START = 47.0 to 8.0
    }
}
