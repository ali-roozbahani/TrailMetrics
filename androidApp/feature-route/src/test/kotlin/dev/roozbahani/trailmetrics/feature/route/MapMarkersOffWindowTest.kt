package dev.roozbahani.trailmetrics.feature.route

import android.widget.FrameLayout
import androidx.activity.ComponentActivity
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import com.google.maps.android.compose.rememberCameraPositionState
import dev.roozbahani.trailmetrics.core.designsystem.theme.TrailMetricsTheme
import dev.roozbahani.trailmetrics.core.map.CurrentLocationMarker
import dev.roozbahani.trailmetrics.core.map.StartFinishMarker
import dev.roozbahani.trailmetrics.core.map.TrailGoogleMap
import dev.roozbahani.trailmetrics.core.testing.FakeGoogleMap
import dev.roozbahani.trailmetrics.core.testing.ShadowMapView
import dev.roozbahani.trailmetrics.domain.model.Coordinates
import dev.roozbahani.trailmetrics.domain.model.RoutePoint
import org.junit.After
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode
import kotlin.test.assertEquals

/**
 * The map can answer when its screen is already being left: the map's content is then composed once more, in a view
 * that is no longer in a window. A marker drawn through a view of its own has no size there, which ended the app.
 */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE) // The marker bitmaps have pixels only with the native graphics.
@Config(sdk = [35], shadows = [ShadowMapView::class])
class MapMarkersOffWindowTest {

    @get:Rule
    val composeRule = createAndroidComposeRule<ComponentActivity>()

    private val fakeMap = FakeGoogleMap()

    @Before
    fun setUp() {
        FakeGoogleMap.installFactories()
        FakeGoogleMap.current = fakeMap
    }

    @After
    fun tearDown() {
        FakeGoogleMap.current = null
        FakeGoogleMap.uninstallFactories()
    }

    @Test
    fun `every marker is drawn when the view of the map has left the window`() {
        val viewOffWindow = FrameLayout(composeRule.activity)
        composeRule.setContent {
            TrailMetricsTheme {
                TrailGoogleMap(cameraPositionState = rememberCameraPositionState()) {
                    CompositionLocalProvider(LocalView provides viewOffWindow) {
                        StartFinishMarker(coordinates = POINT, title = "Start")
                        WaypointMarker(point = RoutePoint(POINT, 0), number = 1, description = "Waypoint", onClick = {})
                        CurrentLocationMarker(coordinates = POINT, direction = 0.0, zoom = 15f)
                        CurrentLocationMarker(coordinates = POINT, direction = 0.0, zoom = 15f, mapBearing = 0.0)
                    }
                }
            }
        }
        composeRule.waitForIdle()

        val drawn = fakeMap.markers.map { marker ->
            marker.icon?.let { it.getColor(it.width / 2, it.height / 2).alpha() == 1f }
        }
        assertEquals(List(size = 4) { true }, drawn, "whether each marker has a bitmap with an opaque middle")
    }

    private companion object {
        val POINT = Coordinates(47.0, 8.0)
    }
}
