package dev.roozbahani.trailmetrics.feature.tracking

import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.ui.unit.DpSize
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import com.google.android.gms.maps.model.CameraPosition
import com.google.android.gms.maps.model.LatLng
import dev.roozbahani.trailmetrics.core.map.toMapWorldPoint
import dev.roozbahani.trailmetrics.domain.model.Coordinates
import dev.roozbahani.trailmetrics.domain.model.MapViewMode
import org.junit.Test
import kotlin.math.cos
import kotlin.math.pow
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

/**
 * Which view the camera shows, when it moves, and how a move by hand is told from a zoom
 * (`design/tracking/spec.md#tracking.recording-2d`, `#tracking.recording-3d` and `#tracking.map-moved`). The cases are
 * those of iOS's `TrackingMapCameraTests`; [cameraPlanFor] is tested in [TrackingScreenStateTest].
 */
class TrackingCameraPlanTest {

    private val following = TrackingCameraRequest(
        mode = MapViewMode.TwoD,
        isModeRead = true,
        pathDirection = null,
        travelDirection = null,
        location = HERE,
        isRecording = true,
        isFollowing = true,
        isSaving = false,
        layout = layout(bottom = 88)
    )
    private val moved = following.copy(isFollowing = false)
    private val in3D = following.copy(mode = MapViewMode.ThreeD)

    private fun layout(top: Int = 168, bottom: Int) =
        TrackingMapLayout(PaddingValues(start = 12.dp, top = top.dp, end = 12.dp, bottom = bottom.dp), PHONE)

    private fun move(
        old: TrackingCameraRequest?,
        new: TrackingCameraRequest,
        plan: CameraPlan = CameraPlan.FollowLastPoint,
        isWholePathShown: Boolean = false,
        areAnimationsOn: Boolean = true
    ) = trackingCameraMove(old, new, plan, isWholePathShown, areAnimationsOn)

    // region the two views

    @Test
    fun `2D is flat and north up whatever the direction, and its arrow points along the path`() {
        val east = following.copy(pathDirection = 90.0, travelDirection = 80.0)

        assertEquals(CameraPosition(TARGET, 16f, 0f, 0f), east.positionAt(TARGET, zoom = 16f, direction = 90.0))
        assertEquals(90.0, east.directionFor(compassHeading = 200.0), "2D has no use for the compass")
        assertEquals(0.0, following.directionFor(compassHeading = 200.0), "north before the direction is known")
    }

    @Test
    fun `3D is tilted by 60 degrees and turned to the direction`() {
        assertEquals(CameraPosition(TARGET, 16f, 60f, 90f), in3D.positionAt(TARGET, zoom = 16f, direction = 90.0))
    }

    @Test
    fun `each view opens at its own zoom, and 3D tilted`() {
        assertEquals(CameraPosition(TARGET, 15f, 0f, 0f), MapViewMode.TwoD.openingPosition(TARGET))
        assertEquals(CameraPosition(TARGET, 17.5f, 60f, 0f), MapViewMode.ThreeD.openingPosition(TARGET))
    }

    @Test
    fun `the size factor is 1 at the opening zoom, changes by a fifth a level and stays between 0_6 and 1_4`() {
        val zooms = listOf(2f, 13f, 14f, 15f, 16f, 17f, 21f)

        val factors = listOf(0.6f, 0.6f, 0.8f, 1f, 1.2f, 1.4f, 1.4f)
        assertEquals(factors, zooms.map { mapSizeFactor(it, MapViewMode.TwoD.openingZoom) })
        assertEquals(factors, zooms.map { mapSizeFactor(it + 2.5f, MapViewMode.ThreeD.openingZoom) })
    }

    @Test
    fun `each step of the size factor is less than a dp of the widest arrow`() {
        val factors = (1200..1800).map { mapSizeFactor(it / 100f, openingZoom = 15f) }.distinct()

        val widestStep = factors.zipWithNext { smaller, larger -> larger - smaller }.max()
        assertTrue(widestStep * 42 < 1, "$widestStep of 42 dp")
        assertEquals(41, factors.size, "the sizes from the smallest to the largest: $factors")
    }

    @Test
    fun `3D points along the compass, without it along the way traveled, and north before that is known`() {
        val east = in3D.copy(pathDirection = 80.0, travelDirection = 90.0)

        assertEquals(200.0, east.directionFor(compassHeading = 200.0))
        assertEquals(90.0, east.directionFor(compassHeading = null))
        assertEquals(0.0, in3D.directionFor(compassHeading = null))
    }

    @Test
    fun `3D puts the location into the lower third and leaves the logo above the controls`() {
        val tilted = layout(bottom = 88).paddingAt(tilt = 1f, LayoutDirection.Ltr)

        val locationY = (tilted.calculateTopPadding() + PHONE.height - tilted.calculateBottomPadding()) / 2
        assertTrue(locationY > PHONE.height * 2 / 3 && locationY < PHONE.height, "the location is at $locationY")
        assertEquals(88.dp, tilted.calculateBottomPadding())
        assertEquals(12.dp, tilted.calculateLeftPadding(LayoutDirection.Ltr))
        assertEquals(168.dp, layout(bottom = 88).paddingAt(tilt = 0f, LayoutDirection.Ltr).calculateTopPadding())
    }

    @Test
    fun `3D keeps the location above tall controls and under a tall card`() {
        val top = tiltedTopPadding(top = 100.dp, bottom = 300.dp, mapHeight = 874.dp)
        assertEquals(534f, ((top + 874.dp - 300.dp) / 2).value, 0.01f)

        assertEquals(560.dp, tiltedTopPadding(top = 560.dp, bottom = 300.dp, mapHeight = 874.dp))
    }

    @Test
    fun `a card beside the logo moves the location up, and the logo stays on its line`() {
        val besideLogo = layout(top = 200, bottom = 288).copy(logoBottom = 16.dp)
        val locationY = { tilt: Float ->
            val padding = besideLogo.paddingAt(tilt, LayoutDirection.Ltr)
            assertEquals(16.dp, padding.calculateBottomPadding())
            (padding.calculateTopPadding() + PHONE.height - padding.calculateBottomPadding()) / 2
        }

        // The least the map can do: its top padding is never negative.
        assertEquals(((PHONE.height - 16.dp) / 2).value, locationY(0f).value, 0.01f)
        assertEquals((PHONE.height - 288.dp - 40.dp).value, locationY(1f).value, 0.01f)
    }

    @Test
    fun `3D before the map is laid out keeps the padding as it is`() {
        assertEquals(168.dp, tiltedTopPadding(top = 168.dp, bottom = 88.dp, mapHeight = 0.dp))
    }

    // endregion

    // region a whole path

    @Test
    fun `a whole path is flat, in the middle of the free part and as large as its margin of 64 allows`() {
        val position = assertNotNull(wholePathPosition(listOf(HERE, NEXT, FAR_EAST), layout(bottom = 88)))

        assertEquals(0f to 0f, position.tilt to position.bearing)
        assertEquals((HERE.longitude + FAR_EAST.longitude) / 2, position.target.longitude, 1e-9)
        val west = LatLng(HERE.latitude, HERE.longitude).toMapWorldPoint().x
        val east = LatLng(FAR_EAST.latitude, FAR_EAST.longitude).toMapWorldPoint().x
        val shownWidth = (east - west) * 256 * 2.0.pow(position.zoom.toDouble())
        assertEquals(402.0 - 24 - 2 * 64, shownWidth, 0.1)
    }

    @Test
    fun `a whole path is in the middle of the free part also where the logo is beside what covers the map`() {
        val path = listOf(HERE, NEXT, FAR_EAST)
        val whole = assertNotNull(wholePathPosition(path, layout(top = 70, bottom = 288)))
        val besideLogo = layout(top = 70, bottom = 288).copy(logoBottom = 16.dp)

        val position = assertNotNull(wholePathPosition(path, besideLogo))

        assertEquals(whole.zoom, position.zoom)
        val shownAt = (besideLogo.paddingAt(0f, LayoutDirection.Ltr).calculateTopPadding() + PHONE.height - 16.dp) / 2
        val freeMiddle = (70.dp + PHONE.height - 288.dp) / 2
        val movedDown = (position.target.toMapWorldPoint().y - whole.target.toMapWorldPoint().y) *
            256 * 2.0.pow(position.zoom.toDouble())
        assertEquals((shownAt - freeMiddle).value.toDouble(), movedDown, 0.1)
    }

    @Test
    fun `a whole path over the date line is not as wide as the world`() {
        val path = listOf(Coordinates(0.0, 179.9), Coordinates(0.0, -179.9))

        val position = assertNotNull(wholePathPosition(path, layout(bottom = 88)))

        assertEquals(180.0, kotlin.math.abs(position.target.longitude), 1e-6)
        assertTrue(position.zoom > 8f, "the zoom is ${position.zoom}")
    }

    @Test
    fun `a path that has not left its first point has the closest zoom, and none is shown before the layout`() {
        assertEquals(21f, wholePathPosition(listOf(HERE, HERE), layout(bottom = 88))?.zoom)
        val notLaidOut = layout(bottom = 88).copy(size = DpSize.Zero)
        assertNull(wholePathPosition(listOf(HERE, NEXT), notLaidOut))
    }

    // endregion

    // region what the SDK is asked for

    /** Where a target asked for at [asked] ends, in dp east and south of [TARGET] on the ground at zoom 15. */
    private fun askedBeside(asked: CameraPosition): Pair<Double, Double> {
        val (from, to) = TARGET.toMapWorldPoint() to asked.target.toMapWorldPoint()
        val worldSize = 256 * 2.0.pow(15)
        return (to.x - from.x) * worldSize to (to.y - from.y) * worldSize
    }

    private fun assertAsked(east: Double, south: Double, asked: CameraPosition) {
        val (askedEast, askedSouth) = askedBeside(asked)
        assertEquals(east, askedEast, 0.1, "east")
        assertEquals(south, askedSouth, 0.1, "south")
    }

    @Test
    fun `a move that keeps the view and the padding is asked for as it is`() {
        val padding = PaddingValues(top = 420.dp, bottom = 88.dp)
        val now = CameraPosition(LatLng(HERE.latitude, FAR_EAST.longitude), 15f, 60f, 90f)
        val position = CameraPosition(TARGET, 15f, 60f, 90f)

        assertEquals(position, positionToAskFor(position, padding, now, padding))
    }

    @Test
    fun `a move to 3D is asked for ahead of the location, by the way both views have to the middle of the map`() {
        val flat = PaddingValues(top = 168.dp, bottom = 88.dp)
        val tilted = PaddingValues(top = 420.dp, bottom = 88.dp)
        val flatView = CameraPosition(TARGET, 15f, 0f, 0f)
        val tiltedView = CameraPosition(TARGET, 15f, 60f, 90f)

        // 40 dp under the middle in 2D. In 3D, which looks east, 166 dp under it: 332.0 on the tilted ground.
        assertAsked(east = 332.0, south = 40.0, positionToAskFor(tiltedView, tilted, flatView, flat))
        assertAsked(east = -332.0, south = -40.0, positionToAskFor(flatView, flat, tiltedView, tilted))
    }

    @Test
    fun `a move with another padding at its end is asked for beside it, also at the sides`() {
        val view = CameraPosition(TARGET, 15f, 0f, 0f)
        val before = PaddingValues(top = 100.dp)
        val after = PaddingValues.Absolute(left = 60.dp, top = 100.dp, bottom = 100.dp)

        assertAsked(east = -30.0, south = 50.0, positionToAskFor(view, after, view, before))
    }

    @Test
    fun `the tilt that a low zoom allows is the one that counts`() {
        val padding = PaddingValues(top = 200.dp)
        val asked = { zoom: Float ->
            val view = CameraPosition(TARGET, zoom, 0f, 0f)
            val tilted = CameraPosition(TARGET, zoom, 60f, 0f)
            askedBeside(positionToAskFor(tilted, padding, view, padding)).second * 2.0.pow(zoom - 15.0)
        }

        listOf(10f to 30.0, 13f to 41.25, 14f to 45.0, 15f to 60.0, 16f to 60.0).forEach { (zoom, tilt) ->
            assertEquals(100 - 100 / cos(Math.toRadians(tilt)), asked(zoom), 0.1, "at zoom $zoom")
        }
    }

    // endregion

    // region following

    @Test
    fun `the first request shows the location at once, or the whole path the screen had shown before a turn`() {
        assertEquals(FOLLOW_AT_ONCE, move(null, following))
        assertEquals(TrackingCameraMove.ShowWholePath, move(null, following, isWholePathShown = true))
        assertEquals(TrackingCameraMove.None, move(null, moved))
    }

    @Test
    fun `an unchanged request moves nothing`() {
        assertEquals(TrackingCameraMove.None, move(following, following))
    }

    @Test
    fun `a new location is followed, without animation when the system's are off`() {
        listOf(following, in3D).forEach { old ->
            val new = old.copy(location = NEXT, pathDirection = 90.0, travelDirection = 90.0)
            assertEquals(FOLLOW, move(old, new))
            assertEquals(FOLLOW_AT_ONCE, move(old, new, areAnimationsOn = false))
        }
    }

    @Test
    fun `the other view is shown while following`() {
        assertEquals(FOLLOW, move(following, in3D))
        assertEquals(FOLLOW_AT_ONCE, move(following, in3D, areAnimationsOn = false))
    }

    @Test
    fun `another layout keeps the location in its place, without animation`() {
        assertEquals(FOLLOW_AT_ONCE, move(following, following.copy(layout = layout(bottom = 200))))
    }

    @Test
    fun `Pause and Resume of a followed session move nothing`() {
        val paused = following.copy(isRecording = false)

        assertEquals(TrackingCameraMove.None, move(following, paused))
        assertEquals(TrackingCameraMove.None, move(paused, following))
    }

    // endregion

    // region a restored path

    @Test
    fun `a restored path is shown whole until the user asks for something else`() {
        val shown = following.copy(isRecording = false)
        assertEquals(TrackingCameraMove.ShowWholePath, move(shown, shown, plan = CameraPlan.FitPath))

        assertEquals(TrackingCameraMove.None, move(shown, shown, isWholePathShown = true))
        assertEquals(
            TrackingCameraMove.ShowWholePath,
            move(shown, shown.copy(layout = layout(bottom = 200)), isWholePathShown = true)
        )
        assertEquals(FOLLOW, move(shown, shown.copy(mode = MapViewMode.ThreeD), isWholePathShown = true))
    }

    @Test
    fun `Resume of a restored session follows the location at once, but not on a map moved by hand`() {
        val shown = following.copy(isRecording = false)

        assertEquals(FOLLOW, move(shown, following, isWholePathShown = true))
        assertEquals(FOLLOW_AT_ONCE, move(shown, following, isWholePathShown = true, areAnimationsOn = false))
        assertEquals(
            TrackingCameraMove.None,
            move(shown.copy(isFollowing = false), moved, isWholePathShown = true)
        )
    }

    @Test
    fun `a stored view read after the restored path leaves the path whole`() {
        val unread = following.copy(isModeRead = false)

        listOf(following, in3D).forEach { read ->
            assertEquals(TrackingCameraMove.ShowWholePath, move(unread, read, isWholePathShown = true))
            assertEquals(FOLLOW_AT_ONCE, move(unread, read))
        }
    }

    // endregion

    // region moved by hand, and Re-center

    @Test
    fun `after a move by hand the camera stays`() {
        assertEquals(TrackingCameraMove.None, move(following, moved))
        assertEquals(TrackingCameraMove.None, move(moved, moved.copy(location = NEXT, pathDirection = 90.0)))
        assertEquals(TrackingCameraMove.None, move(moved, moved.copy(layout = layout(bottom = 200))))
        assertEquals(TrackingCameraMove.None, move(moved, moved, plan = CameraPlan.FitPath))
    }

    @Test
    fun `after a move by hand the other view turns the map where it is`() {
        val new = moved.copy(mode = MapViewMode.ThreeD)

        assertEquals(TrackingCameraMove.Turn(isAnimated = true), move(moved, new))
        assertEquals(TrackingCameraMove.Turn(isAnimated = false), move(moved, new, areAnimationsOn = false))
    }

    @Test
    fun `Re-center follows again, also from a whole path`() {
        listOf(following, in3D).forEach { new ->
            val old = new.copy(isFollowing = false)
            assertEquals(FOLLOW, move(old, new))
            assertEquals(FOLLOW, move(old, new, isWholePathShown = true))
            assertEquals(FOLLOW_AT_ONCE, move(old, new, areAnimationsOn = false))
        }
    }

    // endregion

    // region the picture of a save

    @Test
    fun `while saving the camera is the picture's`() {
        assertEquals(TrackingCameraMove.None, move(following, in3D.copy(location = NEXT, isSaving = true)))
    }

    @Test
    fun `after a failed save the camera goes back to what it showed`() {
        val saving = following.copy(isSaving = true)

        assertEquals(FOLLOW_AT_ONCE, move(saving, following))
        assertEquals(TrackingCameraMove.ShowWholePath, move(saving, following, isWholePathShown = true))
        assertEquals(TrackingCameraMove.Restore, move(moved.copy(isSaving = true), moved))
    }

    // endregion

    // region gestures

    private fun camera(zoom: Float = 15f, bearing: Float = 0f, tilt: Float = 0f, eastDp: Double = 0.0): CameraPosition {
        // At zoom 15 the world is 256 * 2^15 dp wide.
        val target = LatLng(HERE.latitude, HERE.longitude + eastDp * 360 / 8_388_608)
        return CameraPosition(target, zoom, tilt, bearing)
    }

    private fun assertMoreThanZoom(start: CameraPosition, now: CameraPosition) =
        assertTrue(isMoreThanZoom(start, now, PHONE), "from $start to $now")

    private fun assertZoomAlone(start: CameraPosition, now: CameraPosition) =
        assertFalse(isMoreThanZoom(start, now, PHONE), "from $start to $now")

    @Test
    fun `a pan, a rotation and a tilt are more than a zoom`() {
        assertMoreThanZoom(camera(), camera(eastDp = 60.0))
        assertMoreThanZoom(camera(), camera(eastDp = -60.0))
        assertMoreThanZoom(camera(), camera(bearing = 350f))
        assertMoreThanZoom(camera(), camera(tilt = 20f))
        assertMoreThanZoom(camera(tilt = 60f), camera(tilt = 30f))
    }

    @Test
    fun `a pinch that moves the target a little is a zoom alone`() {
        assertZoomAlone(camera(), camera(zoom = 16f))
        assertZoomAlone(camera(), camera(zoom = 16f, bearing = 358f, eastDp = 100.0))
        assertZoomAlone(camera(), camera(zoom = 14f, eastDp = 200.0))
    }

    @Test
    fun `a pinch that moves the target further than its zoom can is a pan`() {
        assertMoreThanZoom(camera(), camera(zoom = 15.1f, eastDp = 120.0))
        assertMoreThanZoom(camera(), camera(zoom = 16f, eastDp = 400.0))
    }

    @Test
    fun `a twist of a wide pinch is a zoom alone, but a rotation that hardly zooms is not`() {
        assertZoomAlone(camera(), camera(zoom = 16.5f, bearing = 338f))
        assertMoreThanZoom(camera(), camera(zoom = 15.2f, bearing = 338f))
        assertMoreThanZoom(camera(), camera(zoom = 18f, bearing = 90f))
    }

    @Test
    fun `a touch that hardly moves the map and a tilt lowered by zooming out are no move`() {
        assertZoomAlone(camera(bearing = 359f), camera(bearing = 1f, eastDp = 5.0))
        assertZoomAlone(camera(tilt = 60f), camera(zoom = 12f, tilt = 37f))
    }

    @Test
    fun `a turn of the map is judged only at rest`() {
        val watch = TrackingGestureWatch()
        watch.onMoveByHand(camera())

        assertFalse(watch.stopsFollowingAt(camera(bearing = 20f), PHONE, isAtRest = false))
        assertTrue(watch.stopsFollowingAt(camera(bearing = 20f), PHONE, isAtRest = true))
    }

    @Test
    fun `a move by hand is measured from its beginning until it ends`() {
        val watch = TrackingGestureWatch()
        assertFalse(watch.isActive)
        assertFalse(watch.stopsFollowingAt(camera(eastDp = 900.0), PHONE, isAtRest = true))
        assertFalse(watch.isZoomedAt(camera(zoom = 10f)))

        watch.onMoveByHand(camera())
        watch.onMoveByHand(camera(eastDp = 60.0))

        assertTrue(watch.stopsFollowingAt(camera(eastDp = 60.0), PHONE, isAtRest = false))
        assertFalse(watch.isZoomedAt(camera(eastDp = 60.0)))
        assertTrue(watch.isZoomedAt(camera(zoom = 15.5f)))

        watch.end()
        assertFalse(watch.stopsFollowingAt(camera(eastDp = 60.0), PHONE, isAtRest = false))
    }

    @Test
    fun `after a gesture a zoom is followed and a move is not`() {
        fun moveAfter(isFollowing: Boolean, isZoomed: Boolean, isWhole: Boolean, areAnimationsOn: Boolean = true) =
            cameraMoveAfterGesture(isFollowing, isZoomed, isWhole, areAnimationsOn)

        assertEquals(FOLLOW, moveAfter(isFollowing = true, isZoomed = true, isWhole = false))
        assertEquals(FOLLOW, moveAfter(isFollowing = true, isZoomed = false, isWhole = false))
        assertEquals(
            FOLLOW_AT_ONCE,
            moveAfter(isFollowing = true, isZoomed = true, isWhole = false, areAnimationsOn = false)
        )
        assertEquals(TrackingCameraMove.None, moveAfter(isFollowing = true, isZoomed = false, isWhole = true))
        assertEquals(TrackingCameraMove.None, moveAfter(isFollowing = false, isZoomed = true, isWhole = false))
    }

    // endregion

    private companion object {
        val HERE = Coordinates(latitude = 52.370, longitude = 4.890)
        val NEXT = Coordinates(latitude = 52.371, longitude = 4.890)
        val FAR_EAST = Coordinates(latitude = 52.370, longitude = 4.990)
        val TARGET = LatLng(HERE.latitude, HERE.longitude)
        val PHONE = DpSize(402.dp, 874.dp)
        val FOLLOW = TrackingCameraMove.Follow(isAnimated = true)
        val FOLLOW_AT_ONCE = TrackingCameraMove.Follow(isAnimated = false)
    }
}
