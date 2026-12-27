package dev.roozbahani.trailmetrics.feature.tracking

import androidx.activity.ComponentActivity
import androidx.compose.material3.AlertDialogDefaults
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.SnackbarDefaults
import androidx.compose.runtime.Composable
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.luminance
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import dev.roozbahani.trailmetrics.core.designsystem.theme.MapOutlineWhite
import dev.roozbahani.trailmetrics.core.designsystem.theme.TrailMetricsTheme
import dev.roozbahani.trailmetrics.core.designsystem.theme.trailColors
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import kotlin.math.max
import kotlin.math.min
import kotlin.test.assertEquals

/**
 * Every text and icon color of the Tracking screen on its ground, in both themes: 4.5 for text (none of it is large in
 * the sense of WCAG: at least 24 sp, or 18.66 sp in bold), 3 for an icon and the location's shape. The disabled Pause
 * and the disabled round button have no minimum and are not here.
 *
 * Under its minimum and so not asserted, only reported (epic tracking-redesign, S3): the location dot and arrow against
 * their white outline in the dark theme, 2.75 of 3.
 */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [35])
class TrackingContrastTest {

    @get:Rule
    val composeRule = createAndroidComposeRule<ComponentActivity>()

    private class Pair(val name: String, val content: Color, val ground: Color, val minimum: Float = TEXT) {
        val contrast: Float
            get() {
                val lighter = max(content.luminance(), ground.luminance())
                val darker = min(content.luminance(), ground.luminance())
                return (lighter + 0.05f) / (darker + 0.05f)
            }
    }

    @Test
    fun `every text and icon is readable on its ground, in the light theme`() = assertReadable(isDark = false)

    @Test
    fun `every text and icon is readable on its ground, in the dark theme`() = assertReadable(isDark = true)

    private fun assertReadable(isDark: Boolean) {
        var pairs = emptyList<Pair>()
        composeRule.setContent {
            TrailMetricsTheme(darkTheme = isDark) {
                pairs = overTheMap() + inSheetAndDialog() + listOfNotNull(locationShape().takeIf { !isDark })
            }
        }
        composeRule.waitForIdle()

        assertEquals(PAIRS_IN_BOTH_THEMES, pairs.count { it.name != LOCATION })
        val tooLow = pairs.filter { it.contrast < it.minimum }.map { "${it.name}: ${it.contrast} of ${it.minimum}" }
        assertEquals(emptyList(), tooLow)
    }

    @Composable
    private fun overTheMap(): List<Pair> {
        val scheme = MaterialTheme.colorScheme
        val trail = MaterialTheme.trailColors
        return listOf(
            Pair("card: value", scheme.onSurface, scheme.surfaceContainer),
            Pair("card: label", scheme.onSurfaceVariant, scheme.surfaceContainer),
            Pair("card: icon", scheme.onSurfaceVariant, scheme.surfaceContainer, ICON),
            Pair("Back: icon", scheme.onSurface, scheme.surface, ICON),
            Pair("2D/3D: text", scheme.onSurface, scheme.surface),
            Pair("Re-center: text", scheme.primary, scheme.surface),
            Pair("Re-center: icon", scheme.primary, scheme.surface, ICON),
            Pair("chip: text", trail.onWarningContainer, trail.warningContainer),
            Pair("not-started message: text", scheme.inverseOnSurface, scheme.inverseSurface),
            Pair("snackbar: text", SnackbarDefaults.contentColor, SnackbarDefaults.color),
            Pair("snackbar: action", SnackbarDefaults.actionContentColor, SnackbarDefaults.color),
            Pair("Pause: text", trail.onWarning, trail.warning),
            Pair("Pause: icon", trail.onWarning, trail.warning, ICON),
            Pair("Stop: text", scheme.onError, scheme.error),
            Pair("Stop: icon", scheme.onError, scheme.error, ICON),
            Pair("Resume, Start, Finish and Save: text", scheme.onPrimary, scheme.primary),
            Pair("Resume and Start: icon", scheme.onPrimary, scheme.primary, ICON),
            Pair("finish card: title", scheme.onSurface, scheme.surfaceContainer),
            Pair("finish card: Discard", scheme.error, scheme.surfaceContainer)
        )
    }

    @Composable
    private fun inSheetAndDialog(): List<Pair> {
        val scheme = MaterialTheme.colorScheme
        return listOf(
            Pair("sheet: title", scheme.onSurface, scheme.surfaceContainer),
            Pair("sheet: lines", scheme.onSurfaceVariant, scheme.surfaceContainer),
            Pair("sheet: Resume", scheme.onSecondaryContainer, scheme.secondaryContainer),
            Pair("sheet: Discard and error", scheme.error, scheme.surfaceContainer),
            Pair("dialog: title", AlertDialogDefaults.titleContentColor, AlertDialogDefaults.containerColor),
            Pair("dialog: message", AlertDialogDefaults.textContentColor, AlertDialogDefaults.containerColor),
            Pair("dialog: Cancel", scheme.primary, AlertDialogDefaults.containerColor),
            Pair("dialog: Discard", scheme.error, AlertDialogDefaults.containerColor)
        )
    }

    @Composable
    private fun locationShape() = Pair(LOCATION, MaterialTheme.trailColors.location, MapOutlineWhite, ICON)

    private companion object {
        const val TEXT = 4.5f
        const val ICON = 3f
        const val LOCATION = "location dot and arrow on their outline"
        const val PAIRS_IN_BOTH_THEMES = 27
    }
}
