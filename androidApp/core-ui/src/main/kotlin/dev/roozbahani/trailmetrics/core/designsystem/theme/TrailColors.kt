package dev.roozbahani.trailmetrics.core.designsystem.theme

import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.ReadOnlyComposable
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.graphics.Color

/** The color tokens that are not Material roles. Read them as `MaterialTheme.trailColors`. */
data class TrailColors(
    val warning: Color,
    val onWarning: Color,
    val warningContainer: Color,
    val onWarningContainer: Color,
    val warningText: Color,
    val waypoint: Color,
    val location: Color
)

// Light outside a TrailMetricsTheme, as MaterialTheme.colorScheme is outside a MaterialTheme.
internal val LocalTrailColors = staticCompositionLocalOf { LightTrailColors }

val MaterialTheme.trailColors: TrailColors
    @Composable
    @ReadOnlyComposable
    get() = LocalTrailColors.current
