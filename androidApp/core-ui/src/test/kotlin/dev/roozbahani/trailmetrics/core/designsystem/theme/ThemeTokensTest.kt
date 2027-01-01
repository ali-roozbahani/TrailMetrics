package dev.roozbahani.trailmetrics.core.designsystem.theme

import androidx.activity.ComponentActivity
import androidx.compose.material3.ColorScheme
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Typography
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.TextUnit
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import java.io.File
import kotlin.test.assertEquals
import kotlin.test.assertNotEquals
import kotlin.test.assertNotNull
import kotlin.test.assertNull

/**
 * What a screen reads inside [TrailMetricsTheme], compared with the tokens' named colors and the type scale.
 *
 * A role whose token has the same value as Material's baseline (white on `onPrimary`, black on `scrim`) reads the same
 * whether `Theme.kt` sets it or not, so no comparison of colors can prove that it is set. For these the tests read
 * `Theme.kt` itself: each scheme must name every role that has a token, with that token's color for that theme.
 */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [35])
class ThemeTokensTest {

    @get:Rule
    val composeRule = createAndroidComposeRule<ComponentActivity>()

    private class Theme(val colorScheme: ColorScheme, val trailColors: TrailColors, val typography: Typography)

    private fun themeFor(isDark: Boolean): Theme {
        var theme: Theme? = null
        composeRule.setContent {
            TrailMetricsTheme(darkTheme = isDark) {
                theme = Theme(MaterialTheme.colorScheme, MaterialTheme.trailColors, MaterialTheme.typography)
            }
        }
        composeRule.waitForIdle()
        return assertNotNull(theme, "the theme's content was composed")
    }

    @Test
    fun `every Material role of the light scheme is its light token`() {
        val scheme = themeFor(isDark = false).colorScheme

        ROLES.forEach { role -> assertEquals(role.light, role.read(scheme), role.name) }
    }

    @Test
    fun `every Material role of the dark scheme is its dark token`() {
        val scheme = themeFor(isDark = true).colorScheme

        ROLES.forEach { role -> assertEquals(role.dark, role.read(scheme), role.name) }
    }

    @Test
    fun `no role of the light scheme is left at Material's baseline`() {
        val scheme = themeFor(isDark = false).colorScheme

        assertNotLeftAtBaseline("lightColorScheme", "Light", scheme, lightColorScheme()) { it.light }
    }

    @Test
    fun `no role of the dark scheme is left at Material's baseline`() {
        val scheme = themeFor(isDark = true).colorScheme

        assertNotLeftAtBaseline("darkColorScheme", "Dark", scheme, darkColorScheme()) { it.dark }
    }

    private fun assertNotLeftAtBaseline(
        builder: String,
        theme: String,
        scheme: ColorScheme,
        baseline: ColorScheme,
        token: (Role) -> Color
    ) {
        ROLES.filter { token(it) != it.read(baseline) }.forEach { role ->
            assertNotEquals(role.read(baseline), role.read(scheme), role.name)
        }
        val expected = ROLES.associate { it.name to it.name.replaceFirstChar(Char::uppercase) + theme }
        assertEquals(expected, rolesSetInSource(builder))
    }

    /** The `role = Name` pairs between the parentheses of the one [builder] call in `Theme.kt`. */
    private fun rolesSetInSource(builder: String): Map<String, String> {
        val arguments = File(THEME_SOURCE).readText().substringAfter("= $builder(\n").substringBefore("\n)")
        return arguments.lines().associate { line ->
            line.substringBefore('=').trim() to line.substringAfter('=').trim().removeSuffix(",")
        }
    }

    @Test
    fun `the custom roles are the light tokens in the light theme`() {
        val colors = themeFor(isDark = false).trailColors

        assertEquals(WarningLight, colors.warning)
        assertEquals(OnWarningLight, colors.onWarning)
        assertEquals(WarningContainerLight, colors.warningContainer)
        assertEquals(OnWarningContainerLight, colors.onWarningContainer)
        assertEquals(WarningTextLight, colors.warningText)
        assertEquals(WaypointLight, colors.waypoint)
        assertEquals(LocationLight, colors.location)
    }

    @Test
    fun `the custom roles are the dark tokens in the dark theme`() {
        val colors = themeFor(isDark = true).trailColors

        assertEquals(WarningDark, colors.warning)
        assertEquals(OnWarningDark, colors.onWarning)
        assertEquals(WarningContainerDark, colors.warningContainer)
        assertEquals(OnWarningContainerDark, colors.onWarningContainer)
        assertEquals(WarningTextDark, colors.warningText)
        assertEquals(WaypointDark, colors.waypoint)
        assertEquals(LocationDark, colors.location)
    }

    @Test
    fun `the fifteen type styles are the tokens' type scale`() {
        val typography = themeFor(isDark = false).typography

        assertEquals(15, TYPE_SCALE.size)
        TYPE_SCALE.forEach { token ->
            val style = token.read(typography)
            assertEquals(FontFamily.Default, style.fontFamily, token.name)
            assertEquals(token.weight, style.fontWeight, token.name)
            assertEquals(token.size, style.fontSize, token.name)
            assertEquals(token.lineHeight, style.lineHeight, token.name)
            assertEquals(token.letterSpacing, style.letterSpacing, token.name)
        }
    }

    @Test
    fun `the type styles keep Material's line height trimming, except bodyLarge`() {
        val typography = themeFor(isDark = false).typography
        val baseline = Typography()

        TYPE_SCALE.filter { it.name != "bodyLarge" }.forEach { token ->
            assertEquals(token.read(baseline).lineHeightStyle, token.read(typography).lineHeightStyle, token.name)
        }
        assertNull(typography.bodyLarge.lineHeightStyle)
    }

    @Test
    fun `the spacing and radius constants are the tokens' values`() {
        val spacing = with(TrailSpacing) {
            listOf(space1, space2, space3, space4, space5, space6, space7, touchAndroid)
        }
        val radii = with(TrailRadius) { listOf(radiusXs, radiusSm, radiusMd, radiusLg, radiusXl, radiusFull) }

        assertEquals(listOf(4.dp, 8.dp, 12.dp, 16.dp, 24.dp, 32.dp, 48.dp, 48.dp), spacing)
        assertEquals(listOf(4.dp, 8.dp, 12.dp, 16.dp, 28.dp, 9999.dp), radii)
    }

    private class Role(val name: String, val light: Color, val dark: Color, val read: (ColorScheme) -> Color)

    private class TypeToken(
        val name: String,
        val weight: FontWeight,
        val size: TextUnit,
        val lineHeight: TextUnit,
        val letterSpacing: TextUnit,
        val read: (Typography) -> TextStyle
    )

    private companion object {
        // Gradle runs a module's unit tests in the module's directory.
        const val THEME_SOURCE =
            "src/main/kotlin/dev/roozbahani/trailmetrics/core/designsystem/theme/Theme.kt"

        val ROLES = listOf(
            Role("primary", PrimaryLight, PrimaryDark) { it.primary },
            Role("onPrimary", OnPrimaryLight, OnPrimaryDark) { it.onPrimary },
            Role("primaryContainer", PrimaryContainerLight, PrimaryContainerDark) { it.primaryContainer },
            Role("onPrimaryContainer", OnPrimaryContainerLight, OnPrimaryContainerDark) { it.onPrimaryContainer },
            Role("secondary", SecondaryLight, SecondaryDark) { it.secondary },
            Role("onSecondary", OnSecondaryLight, OnSecondaryDark) { it.onSecondary },
            Role("secondaryContainer", SecondaryContainerLight, SecondaryContainerDark) { it.secondaryContainer },
            Role("onSecondaryContainer", OnSecondaryContainerLight, OnSecondaryContainerDark) {
                it.onSecondaryContainer
            },
            Role("tertiary", TertiaryLight, TertiaryDark) { it.tertiary },
            Role("onTertiary", OnTertiaryLight, OnTertiaryDark) { it.onTertiary },
            Role("tertiaryContainer", TertiaryContainerLight, TertiaryContainerDark) { it.tertiaryContainer },
            Role("onTertiaryContainer", OnTertiaryContainerLight, OnTertiaryContainerDark) { it.onTertiaryContainer },
            Role("error", ErrorLight, ErrorDark) { it.error },
            Role("onError", OnErrorLight, OnErrorDark) { it.onError },
            Role("errorContainer", ErrorContainerLight, ErrorContainerDark) { it.errorContainer },
            Role("onErrorContainer", OnErrorContainerLight, OnErrorContainerDark) { it.onErrorContainer },
            Role("background", BackgroundLight, BackgroundDark) { it.background },
            Role("onBackground", OnBackgroundLight, OnBackgroundDark) { it.onBackground },
            Role("surface", SurfaceLight, SurfaceDark) { it.surface },
            Role("onSurface", OnSurfaceLight, OnSurfaceDark) { it.onSurface },
            Role("surfaceVariant", SurfaceVariantLight, SurfaceVariantDark) { it.surfaceVariant },
            Role("onSurfaceVariant", OnSurfaceVariantLight, OnSurfaceVariantDark) { it.onSurfaceVariant },
            Role("outline", OutlineLight, OutlineDark) { it.outline },
            Role("outlineVariant", OutlineVariantLight, OutlineVariantDark) { it.outlineVariant },
            Role("inverseSurface", InverseSurfaceLight, InverseSurfaceDark) { it.inverseSurface },
            Role("inverseOnSurface", InverseOnSurfaceLight, InverseOnSurfaceDark) { it.inverseOnSurface },
            Role("inversePrimary", InversePrimaryLight, InversePrimaryDark) { it.inversePrimary },
            Role("surfaceContainerLowest", SurfaceContainerLowestLight, SurfaceContainerLowestDark) {
                it.surfaceContainerLowest
            },
            Role("surfaceContainerLow", SurfaceContainerLowLight, SurfaceContainerLowDark) { it.surfaceContainerLow },
            Role("surfaceContainer", SurfaceContainerLight, SurfaceContainerDark) { it.surfaceContainer },
            Role("surfaceContainerHigh", SurfaceContainerHighLight, SurfaceContainerHighDark) {
                it.surfaceContainerHigh
            },
            Role("surfaceContainerHighest", SurfaceContainerHighestLight, SurfaceContainerHighestDark) {
                it.surfaceContainerHighest
            },
            Role("scrim", ScrimLight, ScrimDark) { it.scrim },
        )

        val TYPE_SCALE = listOf(
            TypeToken("displayLarge", FontWeight.Normal, 57.sp, 64.sp, (-0.25).sp) { it.displayLarge },
            TypeToken("displayMedium", FontWeight.Normal, 45.sp, 52.sp, 0.sp) { it.displayMedium },
            TypeToken("displaySmall", FontWeight.Normal, 36.sp, 44.sp, 0.sp) { it.displaySmall },
            TypeToken("headlineLarge", FontWeight.Normal, 32.sp, 40.sp, 0.sp) { it.headlineLarge },
            TypeToken("headlineMedium", FontWeight.Normal, 28.sp, 36.sp, 0.sp) { it.headlineMedium },
            TypeToken("headlineSmall", FontWeight.Normal, 24.sp, 32.sp, 0.sp) { it.headlineSmall },
            TypeToken("titleLarge", FontWeight.Normal, 22.sp, 28.sp, 0.sp) { it.titleLarge },
            TypeToken("titleMedium", FontWeight.Medium, 16.sp, 24.sp, 0.15.sp) { it.titleMedium },
            TypeToken("titleSmall", FontWeight.Medium, 14.sp, 20.sp, 0.1.sp) { it.titleSmall },
            TypeToken("bodyLarge", FontWeight.Normal, 16.sp, 24.sp, 0.5.sp) { it.bodyLarge },
            TypeToken("bodyMedium", FontWeight.Normal, 14.sp, 20.sp, 0.25.sp) { it.bodyMedium },
            TypeToken("bodySmall", FontWeight.Normal, 12.sp, 16.sp, 0.4.sp) { it.bodySmall },
            TypeToken("labelLarge", FontWeight.Medium, 14.sp, 20.sp, 0.1.sp) { it.labelLarge },
            TypeToken("labelMedium", FontWeight.Medium, 12.sp, 16.sp, 0.5.sp) { it.labelMedium },
            TypeToken("labelSmall", FontWeight.Medium, 11.sp, 16.sp, 0.5.sp) { it.labelSmall },
        )
    }
}
