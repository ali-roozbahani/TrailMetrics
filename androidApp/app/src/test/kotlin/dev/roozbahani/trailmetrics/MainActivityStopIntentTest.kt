package dev.roozbahani.trailmetrics

import android.app.Application
import android.content.Intent
import android.os.Bundle
import dev.roozbahani.trailmetrics.data.tracking.StopTrackingAuthorization
import dev.roozbahani.trailmetrics.data.tracking.TrackingService
import org.junit.Test
import org.junit.runner.RunWith
import org.koin.core.context.GlobalContext
import org.robolectric.Robolectric
import org.robolectric.RobolectricTestRunner
import org.robolectric.android.controller.ActivityController
import org.robolectric.annotation.Config
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue

/**
 * The notification's Stop intent on [MainActivity]. The Activity is only created, not shown, so no screen is
 * composed: `handleStopTrackingIntent` runs in `onCreate` and `onNewIntent` and only sets the requests that the
 * composition root forwards (the discard to [SavedSessionOfferViewModel], tested in
 * `SavedSessionOfferViewModelTest`; the forwarding in `IntentRequestEffectTest`). No Koin is started: the Activity
 * resolves nothing from it.
 */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [35], application = Application::class) // not TrailMetricsApplication: it would start the real Koin
class MainActivityStopIntentTest {

    // What the notification's Stop sends: the action plus the secret of this process.
    private fun stopIntent() = StopTrackingAuthorization.authorize(Intent(TrackingService.ACTION_STOP_TRACKING))

    // What any other app can send: the public action and nothing else.
    private fun outsideStopIntent() = Intent(TrackingService.ACTION_STOP_TRACKING)

    private fun ActivityController<MainActivity>.assertStopRequested() {
        assertTrue(get().discardSessionRequested.value, "discard requested")
        assertTrue(get().stopTrackingRequested.value, "navigation back to Route requested")
    }

    private fun ActivityController<MainActivity>.assertNothingRequested() {
        assertFalse(get().discardSessionRequested.value, "discard requested")
        assertFalse(get().stopTrackingRequested.value, "navigation back to Route requested")
    }

    // Before, the Activity resolved the manager, the scope and the logger from Koin while it handled Stop, so this
    // threw without a Koin context.
    @Test
    fun `the Stop intent is handled with no Koin context`() {
        assertNull(GlobalContext.getOrNull())

        Robolectric.buildActivity(MainActivity::class.java, stopIntent()).create().assertStopRequested()
    }

    @Test
    fun `the Stop intent asks to discard the session and to go back to Route`() {
        Robolectric.buildActivity(MainActivity::class.java, stopIntent()).create().assertStopRequested()
    }

    @Test
    fun `a Stop intent delivered to a running Activity asks to discard the session`() {
        val controller = Robolectric.buildActivity(MainActivity::class.java).create()
        controller.assertNothingRequested()

        controller.newIntent(stopIntent())

        controller.assertStopRequested()
    }

    // What the system does on rotation: the state is saved, the Activity is destroyed and a new one is created from
    // that state, still holding the intent of the first launch.
    private fun ActivityController<MainActivity>.recreateFromSavedState(): ActivityController<MainActivity> {
        val savedState = Bundle()
        saveInstanceState(savedState)
        pause().stop().destroy()
        return Robolectric.buildActivity(MainActivity::class.java, stopIntent()).create(savedState)
    }

    @Test
    fun `a recreated Activity does not ask again for a request already forwarded`() {
        val first = Robolectric.buildActivity(MainActivity::class.java, stopIntent()).create()
        first.assertStopRequested()
        // What the composition root does once it has forwarded the requests.
        first.get().discardSessionRequested.value = false
        first.get().stopTrackingRequested.value = false

        first.recreateFromSavedState().assertNothingRequested()
    }

    @Test
    fun `a request not yet forwarded survives a recreation before the first composition`() {
        // Created only, never composed: the requests are still pending when the Activity is recreated.
        val first = Robolectric.buildActivity(MainActivity::class.java, stopIntent()).create()

        first.recreateFromSavedState().assertStopRequested()
    }

    @Test
    fun `a Stop intent from outside asks for nothing`() {
        Robolectric.buildActivity(MainActivity::class.java, outsideStopIntent()).create().assertNothingRequested()
    }

    @Test
    fun `a Stop intent from outside delivered to a running Activity asks for nothing`() {
        val controller = Robolectric.buildActivity(MainActivity::class.java).create()

        controller.newIntent(outsideStopIntent())

        controller.assertNothingRequested()
    }

    @Test
    fun `a Stop intent with a guessed secret asks for nothing`() {
        val guessed = outsideStopIntent().putExtra("dev.roozbahani.trailmetrics.extra.STOP_TOKEN", "0".repeat(32))

        Robolectric.buildActivity(MainActivity::class.java, guessed).create().assertNothingRequested()
    }

    @Test
    fun `an Activity started without the Stop action asks for nothing`() {
        Robolectric.buildActivity(MainActivity::class.java, Intent(Intent.ACTION_MAIN)).create()
            .assertNothingRequested()
    }

    @Test
    fun `the open action delivered to a running Activity asks to open the live session and discards nothing`() {
        val controller = Robolectric.buildActivity(MainActivity::class.java).create()
        assertFalse(controller.get().openTrackingRequested.value)

        controller.newIntent(Intent(TrackingService.ACTION_OPEN_TRACKING))

        assertTrue(controller.get().openTrackingRequested.value)
        controller.assertNothingRequested()
    }

    @Test
    fun `an Activity created with the Stop action but no secret does not ask to open the session`() {
        val controller = Robolectric.buildActivity(MainActivity::class.java, outsideStopIntent()).create()

        assertFalse(controller.get().openTrackingRequested.value)
    }
}
