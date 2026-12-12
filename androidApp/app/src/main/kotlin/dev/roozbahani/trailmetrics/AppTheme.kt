package dev.roozbahani.trailmetrics

import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalConfiguration
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import dev.roozbahani.trailmetrics.core.designsystem.theme.TrailMetricsTheme
import dev.roozbahani.trailmetrics.domain.model.ThemeMode
import org.koin.androidx.compose.koinViewModel

/**
 * Shows [content] in the theme the user chose, and nothing until that choice is known. [onThemeShown] is called before
 * the first frame of each theme is drawn.
 */
@Composable
internal fun AppTheme(
    onThemeShown: (isDark: Boolean, background: Color) -> Unit,
    viewModel: AppThemeViewModel = koinViewModel(),
    content: @Composable () -> Unit
) {
    val themeMode by viewModel.state.collectAsStateWithLifecycle()
    val isDark = when (themeMode) {
        null -> return
        ThemeMode.System -> isSystemInDarkTheme()
        ThemeMode.Light -> false
        ThemeMode.Dark -> true
    }
    val currentOnThemeShown by rememberUpdatedState(onThemeShown)

    TrailMetricsTheme(darkTheme = isDark) {
        val background = MaterialTheme.colorScheme.background
        // The configuration is a key because enableEdgeToEdge styles the bars again on a configuration change that does
        // not recreate the Activity (a resized window), with the styles of its first call, which follow the system.
        DisposableEffect(isDark, background, LocalConfiguration.current) {
            currentOnThemeShown(isDark, background)
            onDispose {}
        }
        content()
    }
}
