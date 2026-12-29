package dev.roozbahani.trailmetrics.feature.tracking

import android.Manifest
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import androidx.activity.ComponentActivity
import androidx.compose.runtime.State
import androidx.compose.runtime.mutableStateOf
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import com.google.android.gms.maps.model.LatLng
import com.google.android.gms.maps.model.LatLngBounds
import dev.roozbahani.trailmetrics.domain.model.ActivityType
import dev.roozbahani.trailmetrics.domain.model.Coordinates
import dev.roozbahani.trailmetrics.domain.model.MapViewMode
import dev.roozbahani.trailmetrics.domain.model.TrackingMetrics
import dev.roozbahani.trailmetrics.domain.model.TrackingState
import dev.roozbahani.trailmetrics.feature.tracking.TrackingScreenFixture.Companion.END
import dev.roozbahani.trailmetrics.feature.tracking.TrackingScreenFixture.Companion.NEXT
import dev.roozbahani.trailmetrics.feature.tracking.TrackingScreenFixture.Companion.START
import dev.roozbahani.trailmetrics.feature.tracking.TrackingScreenFixture.Companion.WALKED_ROUTE
import dev.roozbahani.trailmetrics.core.testing.FakeGoogleMap
import dev.roozbahani.trailmetrics.core.testing.ShadowMapView
import dev.roozbahani.trailmetrics.feature.tracking.util.MAP_DRAW_LIMIT
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.test.UnconfinedTestDispatcher
import org.junit.After
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config
import java.io.File
import kotlin.coroutines.CoroutineContext
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertIs
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

/**
 * The Finish button's path with a map: `TrackingScreen` keeps the `GoogleMap` that maps-compose's
 * `MapEffect` hands it, and Finish asks it for `snapshot { }`, which on a device calls back later.
 * Here the map is rendered (no `LocalInspectionMode`) over [ShadowMapView], so `MapEffect` gets a
 * real `GoogleMap` built on [FakeGoogleMap]'s delegate; the test decides when each snapshot
 * callback arrives. Everything else is as in [TrackingScreenTest].
 */
@RunWith(RobolectricTestRunner::class)
// en-IE: the metric texts do not depend on the machine's locale (plan D9).
@Config(sdk = [35], qualifiers = "en-rIE-w411dp-h891dp", shadows = [ShadowMapView::class])
class TrackingScreenSnapshotTest {

    @get:Rule
    val composeRule = createAndroidComposeRule<ComponentActivity>()

    // The save runs on this dispatcher (the fixture binds it in Koin as the snapshot dispatcher), so a delivered
    // snapshot is saved before the test goes on.
    @OptIn(ExperimentalCoroutinesApi::class) // UnconfinedTestDispatcher has no stable replacement
    private val snapshotDispatcher = AskedDispatcher(UnconfinedTestDispatcher())
    private val fixture = TrackingScreenFixture(snapshotDispatcher)
    private val robot = TrackingScreenRobot(composeRule)
    private val fakeMap = FakeGoogleMap()
    private var navigateBackCalls = 0

    @Before
    fun setUp() {
        FakeGoogleMap.installFactories()
        FakeGoogleMap.current = fakeMap
        fixture.setUp()
    }

    @After
    fun tearDown() {
        fixture.tearDown()
        FakeGoogleMap.current = null
    }

    /** Starts a session on a rendered map and walks the planned route to its end. */
    private fun showReachedDestination(): TrackingScreenRobot {
        shadowOf(composeRule.activity.application).grantPermissions(
            Manifest.permission.POST_NOTIFICATIONS,
            Manifest.permission.ACCESS_FINE_LOCATION
        )
        robot.setContent(
            startPoint = START,
            plannedRoutePoints = WALKED_ROUTE,
            onNavigateBack = { navigateBackCalls++ },
            inspectionMode = false
        ).waitForIdle()
        fixture.receiveLocation(END, millisAfterStart = 60_000L)
        return robot.waitForIdle().assertCompletedCard()
    }

    private fun grantPermissions() = shadowOf(composeRule.activity.application).grantPermissions(
        Manifest.permission.POST_NOTIFICATIONS,
        Manifest.permission.ACCESS_FINE_LOCATION
    )

    private fun showMap() = robot.setContent(
        startPoint = START,
        plannedRoutePoints = emptyList(),
        onNavigateBack = { navigateBackCalls++ },
        inspectionMode = false
    )

    private fun List<Coordinates>.asLatLngs() = map { LatLng(it.latitude, it.longitude) }

    @Test
    fun `a live session with no planned route draws the recorded path as a line`() {
        grantPermissions()
        showMap().waitForIdle()
        fixture.receiveLocation(NEXT, millisAfterStart = 30_000L)
        robot.waitForIdle()

        assertEquals(listOf(listOf(START, NEXT).asLatLngs()), fakeMap.polylinePoints.takeLast(1))
    }

    @Test
    fun `a restored paused session draws its recorded path as a line`() {
        grantPermissions()
        fixture.store.stored = TrackingState.Paused(
            TrackingMetrics(
                elapsedMillis = 30_000L,
                lastUpdateElapsedRealtimeMillis = TrackingScreenFixture.START_ELAPSED_REALTIME,
                distanceMeters = 111.0,
                path = WALKED_ROUTE
            )
        )
        fixture.store.storedActivityType = ActivityType.Cycling
        fixture.store.storedStartedAtEpochMillis = TrackingScreenFixture.STARTED_AT
        showMap()
        robot.waitForIdle()

        assertEquals(listOf(WALKED_ROUTE.asLatLngs()), fakeMap.polylinePoints.takeLast(1))
    }

    @Test
    fun `a resumed session draws one polyline per segment and none between them`() {
        val afterPause = Coordinates(latitude = 52.010, longitude = 13.010)
        val afterPauseNext = Coordinates(latitude = 52.011, longitude = 13.010)
        grantPermissions()
        showMap().waitForIdle()
        fixture.receiveLocation(NEXT, millisAfterStart = 30_000L)
        robot.waitForIdle().clickPause().waitForIdle().clickResume().waitForIdle()

        fixture.receiveLocation(afterPause, millisAfterStart = 90_000L)
        robot.waitForIdle()
        // A one-point segment adds no line.
        assertEquals(listOf(START, NEXT).asLatLngs(), fakeMap.polylinePoints.last())
        fixture.receiveLocation(afterPauseNext, millisAfterStart = 93_000L)
        robot.waitForIdle()

        assertEquals(listOf(afterPause, afterPauseNext).asLatLngs(), fakeMap.polylinePoints.last())
        assertNoLineJoins(NEXT, afterPause)
    }

    @Test
    fun `a restored session resumed draws its stored points and the new segment apart`() {
        val afterResume = Coordinates(latitude = 52.020, longitude = 13.020)
        val afterResumeNext = Coordinates(latitude = 52.021, longitude = 13.020)
        grantPermissions()
        fixture.store.stored = TrackingState.Paused(
            TrackingMetrics(
                elapsedMillis = 30_000L,
                lastUpdateElapsedRealtimeMillis = TrackingScreenFixture.START_ELAPSED_REALTIME,
                distanceMeters = 111.0,
                path = WALKED_ROUTE
            )
        )
        fixture.store.storedActivityType = ActivityType.Cycling
        fixture.store.storedStartedAtEpochMillis = TrackingScreenFixture.STARTED_AT
        showMap()
        robot.waitForIdle().clickResume().waitForIdle()

        fixture.receiveLocation(afterResume, millisAfterStart = 60_000L)
        fixture.receiveLocation(afterResumeNext, millisAfterStart = 63_000L)
        robot.waitForIdle()

        assertEquals(listOf(afterResume, afterResumeNext).asLatLngs(), fakeMap.polylinePoints.last())
        assertNoLineJoins(END, afterResume)
    }

    /** No polyline the map was given has [before] followed by [after]: the straight line across a pause. */
    private fun assertNoLineJoins(before: Coordinates, after: Coordinates) {
        val chord = listOf(before, after).asLatLngs()
        fakeMap.polylinePoints.forEach { line ->
            assertFalse(line.windowed(2).contains(chord), "a line joins $before to $after: $line")
        }
    }

    private fun filesDir(): File = composeRule.activity.filesDir

    @Test
    fun `Finish waits for the map snapshot and saves the activity with the snapshot file`() {
        showReachedDestination().clickFinish().waitForIdle()

        assertEquals(1, fakeMap.snapshotRequests)
        assertEquals(0, fixture.activityHistoryRepository.savedActivities.size, "nothing saved before the snapshot")
        assertEquals(0, navigateBackCalls)

        composeRule.runOnUiThread { fakeMap.deliverSnapshot(bitmap(width = 300, height = 200)) }
        robot.waitForIdle()

        val path = assertNotNull(fixture.activityHistoryRepository.savedActivities.single().snapshotFilePath)
        assertSnapshotFileUnderFilesDir(path)
        assertEquals(listOf(File(path).canonicalFile), snapshotFiles().map { it.canonicalFile }, "one file, referenced")
        assertEquals(1, navigateBackCalls)
    }

    @Test
    fun `Finish shows the whole recorded path in the free part of the History card before the picture is taken`() {
        showReachedDestination()
        val fitsBefore = fakeMap.cameraFits.size

        robot.clickFinish().waitForIdle()

        val fit = fakeMap.cameraFits.drop(fitsBefore).single()
        val bounds = LatLngBounds.builder().apply { listOf(START, END).asLatLngs().forEach { include(it) } }.build()
        assertEquals(bounds, fit.bounds)
        val metrics = composeRule.activity.resources.displayMetrics
        // The SDK takes the map's padding off the size a fit is given.
        val padding = assertNotNull(fakeMap.padding, "left, top, right, bottom")
        val width = fit.width - padding[0] - padding[2]
        val height = fit.height - padding[1] - padding[3]
        assertTrue(width in 1 until metrics.widthPixels, "the fit is $width wide")
        assertTrue(height in 1..(MAX_BOX_HEIGHT_DP * metrics.density).toInt(), "the fit is $height high")
        assertEquals(emptyList(), fakeMap.cameraZooms, "a path that needs less zoom keeps its fit")
        assertEquals(1, fakeMap.snapshotRequests)
    }

    @Test
    fun `the picture of a session shown in 3D is flat and north up, with the flat arrow`() {
        val camera = MovingCamera(fakeMap)
        fixture.mapViewModeRepository.finishFirstRead(MapViewMode.ThreeD)
        showReachedDestination()
        assertEquals(55f, camera.position.tilt)
        assertFalse(fakeMap.markers.last { it.isOnMap }.isFlat, "3D shows the solid arrow")
        assertEquals(true, fakeMap.buildingsEnabled)
        var pictured: Triple<Boolean, Float, Boolean?>? = null
        camera.onSnapshot = {
            pictured = fakeMap.markers.last { it.isOnMap }.run { Triple(isFlat, rotation, fakeMap.buildingsEnabled) }
        }

        robot.clickFinish().waitForIdle()

        assertEquals(1, fakeMap.snapshotRequests)
        assertEquals(0f to 0f, camera.position.tilt to camera.position.bearing)
        // Along the path, which leads north.
        assertEquals(Triple(true, 0f, false), pictured, "flat, its rotation, the buildings")
    }

    @Test
    fun `Finish does not show a short path closer than the live map`() {
        fakeMap.cameraZoom = 20f

        showReachedDestination().clickFinish().waitForIdle()

        assertEquals(listOf(15f), fakeMap.cameraZooms)
    }

    @Test
    fun `Finish on a map that never draws takes the picture after the limit and saves the activity`() {
        showReachedDestination()
        fakeMap.drawsTiles = false
        composeRule.mainClock.autoAdvance = false
        robot.clickFinish()
        composeRule.mainClock.advanceTimeBy(MAP_DRAW_LIMIT.inWholeMilliseconds / 2)
        assertEquals(0, fakeMap.snapshotRequests, "the picture waits for the map")

        composeRule.mainClock.advanceTimeBy(MAP_DRAW_LIMIT.inWholeMilliseconds)
        assertEquals(1, fakeMap.snapshotRequests)
        composeRule.mainClock.autoAdvance = true
        composeRule.runOnUiThread { fakeMap.deliverSnapshot(bitmap(width = 300, height = 200)) }
        robot.waitForIdle()

        assertNotNull(fixture.activityHistoryRepository.savedActivities.single().snapshotFilePath)
    }

    @Test
    fun `Discard cannot be tapped while Finish waits for the map snapshot`() {
        showReachedDestination().assertDiscardEnabled(true).clickFinish().waitForIdle()
        robot.assertDiscardEnabled(false)

        composeRule.runOnUiThread { fakeMap.deliverSnapshot(bitmap(width = 300, height = 200)) }
        robot.waitForIdle()

        assertEquals(1, fixture.activityHistoryRepository.savedActivities.size, "the Finish saved the session")
    }

    @Test
    fun `the snapshot is saved on the dispatcher Koin provides`() {
        showReachedDestination().clickFinish().waitForIdle()
        assertEquals(0, snapshotDispatcher.asked, "nothing is saved before the snapshot arrives")

        composeRule.runOnUiThread { fakeMap.deliverSnapshot(bitmap(width = 300, height = 200)) }
        robot.waitForIdle()

        assertTrue(snapshotDispatcher.asked > 0, "the save went through the injected dispatcher")
        assertNotNull(fixture.activityHistoryRepository.savedActivities.single().snapshotFilePath)
    }

    @Test
    fun `a double tap on Finish with both snapshots delivered later saves one activity and signals Saved once`() {
        showReachedDestination().doubleTapFinish().waitForIdle()

        assertEquals(1, fakeMap.snapshotRequests, "no second snapshot while the first is pending")
        assertEquals(0, fixture.activityHistoryRepository.savedActivities.size)

        composeRule.runOnUiThread { fakeMap.deliverSnapshot(bitmap(width = 300, height = 200)) }
        robot.waitForIdle()

        assertEquals(1, fixture.activityHistoryRepository.savedActivities.size)
        assertEquals(1, navigateBackCalls)
        val record = fixture.activityHistoryRepository.savedActivities.single()
        assertSnapshotFileUnderFilesDir(assertNotNull(record.snapshotFilePath))
    }

    @Test
    fun `a double tap on Finish whose first save is slow saves one activity`() {
        val gate = CompletableDeferred<Unit>()
        fixture.activityHistoryRepository.saveActivityGate = gate
        showReachedDestination().clickFinish().waitForIdle()

        composeRule.runOnUiThread { fakeMap.deliverSnapshot(bitmap(width = 300, height = 200)) }
        robot.waitForIdle()
        assertEquals(0, fixture.activityHistoryRepository.savedActivities.size)

        // The snapshot's callback released the screen's guard: a second tap during the slow save
        // reaches the ViewModel, whose own guard keeps it from saving the session twice.
        // The file name has millisecond resolution: move the first file aside so that a second write
        // in the same millisecond is counted instead of overwriting it.
        val first = snapshotFiles().single()
        assertTrue(first.renameTo(File(first.parentFile, "first_${first.name}")))
        robot.clickFinish().waitForIdle()
        composeRule.runOnUiThread { fakeMap.deliverSnapshot(bitmap(width = 300, height = 200)) }
        robot.waitForIdle()
        assertEquals(1, snapshotFiles().size, "the second snapshot's file is deleted while the save still runs")
        gate.complete(Unit)
        robot.waitForIdle()

        assertEquals(1, fixture.activityHistoryRepository.savedActivities.size)
        assertEquals(1, navigateBackCalls)
        assertEquals(listOf("first_${first.name}"), snapshotFiles().map { it.name })
    }

    @Test
    fun `a snapshot without a bitmap saves the activity without a snapshot file`() {
        showReachedDestination().clickFinish().waitForIdle()

        composeRule.runOnUiThread { fakeMap.deliverSnapshot(null) }
        robot.waitForIdle()

        assertNull(fixture.activityHistoryRepository.savedActivities.single().snapshotFilePath)
        assertEquals(1, navigateBackCalls)
    }

    @Test
    fun `a double tap on Finish asks the map for one snapshot`() {
        showReachedDestination().doubleTapFinish().waitForIdle()

        assertEquals(1, fakeMap.snapshotRequests, "no second snapshot while the first is pending")
    }

    @Test
    fun `a double tap on Finish writes one snapshot file and saves one activity once its snapshot arrives`() {
        showReachedDestination().doubleTapFinish().waitForIdle()

        composeRule.runOnUiThread { fakeMap.deliverSnapshot(bitmap(width = 300, height = 200)) }
        robot.waitForIdle()

        val file = snapshotFiles().single()
        val record = fixture.activityHistoryRepository.savedActivities.single()
        assertEquals(file.canonicalFile, File(assertNotNull(record.snapshotFilePath)).canonicalFile)
        assertEquals(1, navigateBackCalls, "Saved once")
    }

    @Test
    fun `a double tap on Finish leaves one snapshot file after every requested snapshot has arrived`() {
        showReachedDestination().doubleTapFinish().waitForIdle()

        composeRule.runOnUiThread { fakeMap.deliverSnapshot(bitmap(width = 300, height = 200)) }
        robot.waitForIdle()
        // The file name has millisecond resolution: move the first file aside so that a second write
        // in the same millisecond is counted instead of overwriting it. The count does not change.
        val first = snapshotFiles().single()
        assertTrue(first.renameTo(File(first.parentFile, "first_${first.name}")))
        while (fakeMap.pendingSnapshotCount > 0) {
            composeRule.runOnUiThread { fakeMap.deliverSnapshot(bitmap(width = 300, height = 200)) }
            robot.waitForIdle()
        }

        assertEquals(1, snapshotFiles().size, "files in filesDir: ${snapshotFiles().map { it.name }}")
        assertEquals(1, fixture.activityHistoryRepository.savedActivities.size)
        assertEquals(1, navigateBackCalls)
    }

    @Test
    fun `a Finish after a failed save reuses the kept snapshot file and saves the activity`() {
        fixture.activityHistoryRepository.saveActivityFailure = IllegalStateException("disk full")
        showReachedDestination().clickFinish().waitForIdle()
        composeRule.runOnUiThread { fakeMap.deliverSnapshot(bitmap(width = 300, height = 200)) }
        robot.waitForIdle()
        assertEquals(0, fixture.activityHistoryRepository.savedActivities.size)
        assertEquals(0, navigateBackCalls)
        val kept = snapshotFiles().single()

        fixture.activityHistoryRepository.saveActivityFailure = null
        robot.clickFinish().waitForIdle()

        assertEquals(1, fakeMap.snapshotRequests, "the retry sends the kept file and asks for no new snapshot")
        val record = fixture.activityHistoryRepository.savedActivities.single()
        assertSnapshotFileUnderFilesDir(assertNotNull(record.snapshotFilePath))
        assertEquals(listOf(kept.canonicalFile), snapshotFiles().map { it.canonicalFile })
        assertEquals(kept.canonicalFile, File(record.snapshotFilePath!!).canonicalFile)
        assertEquals(1, navigateBackCalls)
    }

    @Test
    fun `a snapshot without a bitmap finishes once and does not block a later tap`() {
        // The first save fails, so the session is kept and the card stays for a later tap.
        fixture.activityHistoryRepository.saveActivityFailure = IllegalStateException("disk full")
        showReachedDestination().clickFinish().waitForIdle()
        composeRule.runOnUiThread { fakeMap.deliverSnapshot(null) }
        robot.waitForIdle()

        assertEquals(0, fixture.activityHistoryRepository.savedActivities.size)
        assertEquals(0, navigateBackCalls)
        assertEquals(emptyList(), snapshotFiles())

        fixture.activityHistoryRepository.saveActivityFailure = null
        robot.assertCompletedCard().clickFinish().waitForIdle()
        assertEquals(2, fakeMap.snapshotRequests, "the callback without a bitmap released the guard")
        composeRule.runOnUiThread { fakeMap.deliverSnapshot(null) }
        robot.waitForIdle()
        assertNull(fixture.activityHistoryRepository.savedActivities.single().snapshotFilePath)
        assertEquals(1, navigateBackCalls)
        assertEquals(emptyList(), snapshotFiles())
    }

    /** A session with no plan on a rendered map, 222 m long, with the stop sheet open. */
    private fun showStopSheet(isRootShown: State<Boolean> = mutableStateOf(true)): TrackingScreenRobot {
        grantPermissions()
        robot.setContent(
            startPoint = START,
            plannedRoutePoints = emptyList(),
            onNavigateBack = { navigateBackCalls++ },
            inspectionMode = false,
            isRootShown = isRootShown
        ).waitForIdle()
        fixture.walkSaveableDistance()
        return robot.waitForIdle().clickStop().waitForIdle().assertStopSheetShown()
    }

    @Test
    fun `a double tap on Save in the sheet takes one picture and saves one activity with it`() {
        showStopSheet().tapInSheetAtOnce(R.string.btn_stop_sheet_save, R.string.btn_stop_sheet_save).waitForIdle()

        assertEquals(1, fakeMap.snapshotRequests, "no second snapshot while the first is pending")
        composeRule.runOnUiThread { fakeMap.deliverSnapshot(bitmap(width = 300, height = 200)) }
        robot.waitForIdle()

        val file = snapshotFiles().single()
        val record = fixture.activityHistoryRepository.savedActivities.single()
        assertEquals(file.canonicalFile, File(assertNotNull(record.snapshotFilePath)).canonicalFile)
        assertEquals(1, navigateBackCalls)
    }

    @Test
    fun `the session cannot be resumed, discarded or left while Save waits for its picture`() {
        // Resume right after Save, before the button is drawn disabled.
        showStopSheet().tapInSheetAtOnce(R.string.btn_stop_sheet_save, R.string.btn_tracking_resume).waitForIdle()

        robot.assertSheetButtonsEnabled(false)
            .closeStopSheet()
            .pressSystemBackOnTopWindow()
            .assertStopSheetShown()
        assertIs<TrackingState.Paused>(fixture.sessionManager.currentState.value)

        composeRule.runOnUiThread { fakeMap.deliverSnapshot(bitmap(width = 300, height = 200)) }
        robot.waitForIdle()
        assertEquals(1, fixture.activityHistoryRepository.savedActivities.size)
        assertEquals(1, navigateBackCalls)
    }

    @Test
    fun `a Save after a failed one reuses the kept picture`() {
        fixture.activityHistoryRepository.saveActivityFailure = IllegalStateException("disk full")
        showStopSheet().clickSheetSave().waitForIdle()
        composeRule.runOnUiThread { fakeMap.deliverSnapshot(bitmap(width = 300, height = 200)) }
        robot.waitForIdle().assertStopSheetShown()
        val kept = snapshotFiles().single()

        fixture.activityHistoryRepository.saveActivityFailure = null
        robot.clickSheetSave().waitForIdle()

        assertEquals(1, fakeMap.snapshotRequests, "the retry asks for no new snapshot")
        val record = fixture.activityHistoryRepository.savedActivities.single()
        assertEquals(kept.canonicalFile, File(assertNotNull(record.snapshotFilePath)).canonicalFile)
        assertEquals(listOf(kept.canonicalFile), snapshotFiles().map { it.canonicalFile })
    }

    @Test
    fun `leaving the screen while Save waits for its picture leaves no file and keeps the paused session`() {
        val isRootShown = mutableStateOf(true)
        showStopSheet(isRootShown).clickSheetSave().waitForIdle()
        assertEquals(1, fakeMap.snapshotRequests)

        isRootShown.value = false
        robot.waitForIdle()
        composeRule.runOnUiThread { fakeMap.deliverSnapshot(bitmap(width = 300, height = 200)) }
        robot.waitForIdle()

        assertEquals(emptyList(), snapshotFiles())
        assertEquals(emptyList(), fixture.activityHistoryRepository.savedActivities)
        assertIs<TrackingState.Paused>(fixture.store.stored)
        assertNotNull(fixture.sessionManager.stopRequest.value, "the sheet is there again when the screen is")
    }

    private fun snapshotFiles(): List<File> = filesDir().listFiles { file -> file.isFile }.orEmpty().toList()

    private fun assertSnapshotFileUnderFilesDir(path: String) {
        val file = File(path)
        assertTrue(file.isFile, "$path exists")
        assertEquals(filesDir().canonicalFile, file.canonicalFile.parentFile)
        assertTrue(file.name.endsWith(".png"), "$path is a PNG file name")
        assertNotNull(BitmapFactory.decodeFile(path), "$path decodes")
    }

    private fun bitmap(width: Int, height: Int): Bitmap = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)

    private companion object {
        /** The free 64 dp of the card, in the picture of a phone of 411 dp. */
        const val MAX_BOX_HEIGHT_DP = 70
    }

    /** Delegates to [delegate] and counts how often `withContext` asked whether it must switch to it. */
    private class AskedDispatcher(private val delegate: CoroutineDispatcher) : CoroutineDispatcher() {
        var asked = 0
            private set

        override fun isDispatchNeeded(context: CoroutineContext): Boolean {
            asked++
            return delegate.isDispatchNeeded(context)
        }

        override fun dispatch(context: CoroutineContext, block: Runnable) = delegate.dispatch(context, block)
    }
}
