package dev.roozbahani.trailmetrics.core.designsystem.theme

import androidx.compose.ui.unit.dp

/**
 * The spacing tokens of `design/tokens.json`. The token `touch-ios` is left out: it is the minimum touch target on iOS,
 * and [touchAndroid] is the one that applies here.
 */
object TrailSpacing {
    val space1 = 4.dp
    val space2 = 8.dp
    val space3 = 12.dp
    val space4 = 16.dp
    val space5 = 24.dp
    val space6 = 32.dp
    val space7 = 48.dp
    val touchAndroid = 48.dp
}
