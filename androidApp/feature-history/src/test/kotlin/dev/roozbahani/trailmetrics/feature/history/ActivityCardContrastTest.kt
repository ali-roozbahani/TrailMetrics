package dev.roozbahani.trailmetrics.feature.history

import androidx.activity.ComponentActivity
import androidx.compose.material3.ColorScheme
import androidx.compose.material3.MaterialTheme
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.compositeOver
import androidx.compose.ui.graphics.luminance
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import dev.roozbahani.trailmetrics.core.designsystem.theme.TrailMetricsTheme
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import kotlin.math.max
import kotlin.math.min
import kotlin.test.assertNotNull
import kotlin.test.assertTrue

/** The History card's values and labels stay readable on the overlay, whatever the image under it shows. */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [35])
class ActivityCardContrastTest {

    @get:Rule
    val composeRule = createAndroidComposeRule<ComponentActivity>()

    @Test
    fun `the text is readable where the overlay is thinnest, in the light theme`() = assertReadable(isDark = false)

    @Test
    fun `the text is readable where the overlay is thinnest, in the dark theme`() = assertReadable(isDark = true)

    private fun assertReadable(isDark: Boolean) {
        val colors = colorsOf(isDark)
        val overlay = colors.surfaceContainerHighest.copy(alpha = OVERLAY_NEARLY_SOLID_ALPHA)
        listOf(Color.White, Color.Black, colors.primary).forEach { image ->
            val background = overlay.compositeOver(image)
            listOf(colors.onSurface, colors.onSurfaceVariant).forEach { text ->
                val contrast = contrast(text, background)
                assertTrue(contrast >= WCAG_AA_TEXT, "$text on $background (image $image): $contrast")
            }
        }
    }

    private fun colorsOf(isDark: Boolean): ColorScheme {
        var colors: ColorScheme? = null
        composeRule.setContent {
            TrailMetricsTheme(darkTheme = isDark) { colors = MaterialTheme.colorScheme }
        }
        composeRule.waitForIdle()
        return assertNotNull(colors)
    }

    private fun contrast(one: Color, other: Color): Float {
        val lighter = max(one.luminance(), other.luminance())
        val darker = min(one.luminance(), other.luminance())
        return (lighter + 0.05f) / (darker + 0.05f)
    }

    private companion object {
        const val WCAG_AA_TEXT = 4.5f
    }
}
