package dev.roozbahani.trailmetrics

import androidx.lifecycle.ViewModel
import dev.roozbahani.trailmetrics.domain.model.ThemeMode
import dev.roozbahani.trailmetrics.domain.repository.ThemeModeRepository
import kotlinx.coroutines.flow.StateFlow

/** The theme choice for [AppTheme], which resolves it here because the Activity resolves nothing from Koin. */
class AppThemeViewModel(themeModeRepository: ThemeModeRepository) : ViewModel() {

    /** Null until the stored choice has been read. */
    val state: StateFlow<ThemeMode?> = themeModeRepository.themeMode
}
