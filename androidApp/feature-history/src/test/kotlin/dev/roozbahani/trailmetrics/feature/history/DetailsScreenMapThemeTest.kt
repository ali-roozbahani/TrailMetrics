package dev.roozbahani.trailmetrics.feature.history

import androidx.activity.ComponentActivity
import androidx.compose.material3.ColorScheme
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.SnackbarHostState
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.platform.LocalInspectionMode
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import com.google.android.gms.maps.model.MapColorScheme
import dev.roozbahani.trailmetrics.core.designsystem.theme.TrailMetricsTheme
import dev.roozbahani.trailmetrics.core.testing.FakeGoogleMap
import dev.roozbahani.trailmetrics.core.testing.ShadowMapView
import dev.roozbahani.trailmetrics.domain.model.Coordinates
import dev.roozbahani.trailmetrics.feature.history.fakes.activityRecord
import org.junit.After
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode
import kotlin.test.assertEquals
import kotlin.test.assertNotNull

/** The Details map's style, its two lines and its start pin in both themes and after a change while it is shown. */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE) // The marker bitmaps have pixels only with the native graphics.
@Config(sdk = [35], qualifiers = "en-rIE-w411dp-h891dp", shadows = [ShadowMapView::class])
class DetailsScreenMapThemeTest {

    @get:Rule
    val composeRule = createAndroidComposeRule<ComponentActivity>()

    private val fakeMap = FakeGoogleMap()
    private var isDarkTheme by mutableStateOf(false)
    private var colorScheme: ColorScheme? = null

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

    private fun assertMapColors(mapColorScheme: Int) {
        val colors = assertNotNull(colorScheme)
        assertEquals(mapColorScheme, fakeMap.mapColorScheme)
        assertEquals(
            listOf(colors.onSurfaceVariant.copy(alpha = 0.6f).toArgb(), colors.primary.toArgb()),
            fakeMap.polylines.map { it.color },
            "the planned route, then the recorded path"
        )
        val pin = assertNotNull(fakeMap.markers.single().icon, "the start pin is a bitmap")
        assertEquals(colors.primary.toArgb(), pin.getPixel(pin.width / 2, pin.height / 10))
        assertEquals(colors.onPrimary.toArgb(), pin.getPixel(pin.width / 2, pin.width / 2))
    }

    @Test
    fun `a theme change while the map is shown recolors the map, its lines and its pin`() {
        composeRule.setContent {
            TrailMetricsTheme(darkTheme = isDarkTheme) {
                colorScheme = MaterialTheme.colorScheme
                CompositionLocalProvider(LocalInspectionMode provides false) {
                    DetailsScreen(
                        state = DetailsState(activity = ACTIVITY, isLoading = false),
                        onAction = {},
                        onNavigateBack = {},
                        snackBarHostState = remember { SnackbarHostState() }
                    )
                }
            }
        }
        composeRule.waitForIdle()
        assertMapColors(MapColorScheme.LIGHT)

        isDarkTheme = true
        composeRule.waitForIdle()

        assertMapColors(MapColorScheme.DARK)
    }

    private companion object {
        val ACTIVITY = activityRecord(id = 1).copy(
            plannedRoutePoints = listOf(
                Coordinates(latitude = 52.52, longitude = 13.405),
                Coordinates(latitude = 52.53, longitude = 13.42)
            )
        )
    }
}
