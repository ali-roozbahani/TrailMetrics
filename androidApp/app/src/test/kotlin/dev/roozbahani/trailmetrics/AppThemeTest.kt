package dev.roozbahani.trailmetrics

import android.app.Application
import android.content.res.Configuration
import androidx.activity.ComponentActivity
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import dev.roozbahani.trailmetrics.core.designsystem.theme.TrailMetricsTheme
import dev.roozbahani.trailmetrics.core.testing.FakeThemeModeRepository
import dev.roozbahani.trailmetrics.domain.model.ThemeMode
import kotlinx.coroutines.runBlocking
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import kotlin.test.assertEquals
import kotlin.test.assertNull

/** [AppTheme] on its own: the theme its content is shown in for each choice, and when it changes. */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [35], application = Application::class) // not TrailMetricsApplication: it would start the real Koin
class AppThemeTest {

    @get:Rule
    val composeRule = createAndroidComposeRule<ComponentActivity>()

    private val repository = FakeThemeModeRepository()
    private var systemNightMode by mutableIntStateOf(Configuration.UI_MODE_NIGHT_NO)
    private val backgrounds = mutableMapOf<Boolean, Color>()
    private val shownThemes = mutableListOf<Pair<Boolean, Color>>()
    private var contentBackground: Color? = null

    /** Also composes both themes outside [AppTheme], for the backgrounds to compare with. */
    private fun show() {
        val viewModel = AppThemeViewModel(repository)
        composeRule.setContent {
            listOf(false, true).forEach { isDark ->
                TrailMetricsTheme(darkTheme = isDark) { backgrounds[isDark] = MaterialTheme.colorScheme.background }
            }
            val configuration = Configuration(LocalConfiguration.current).apply { uiMode = systemNightMode }
            CompositionLocalProvider(LocalConfiguration provides configuration) {
                AppTheme(
                    onThemeShown = { isDark, background -> shownThemes += isDark to background },
                    viewModel = viewModel
                ) { contentBackground = MaterialTheme.colorScheme.background }
            }
        }
        composeRule.waitForIdle()
    }

    private fun choose(mode: ThemeMode) {
        runBlocking { repository.setThemeMode(mode) }
        composeRule.waitForIdle()
    }

    private fun assertShown(isDark: Boolean) {
        val background = backgrounds.getValue(isDark)
        assertEquals(background, contentBackground)
        assertEquals(isDark to background, shownThemes.last())
    }

    @Test
    fun `nothing is shown before the first value, and the stored theme is the first one shown`() {
        show()
        assertNull(contentBackground)
        assertEquals(emptyList(), shownThemes)

        repository.finishFirstRead(ThemeMode.Dark)
        composeRule.waitForIdle()

        assertShown(isDark = true)
        assertEquals(1, shownThemes.size)
    }

    @Test
    fun `Light and Dark do not follow the system`() {
        repository.finishFirstRead(ThemeMode.Light)
        systemNightMode = Configuration.UI_MODE_NIGHT_YES
        show()
        assertShown(isDark = false)

        systemNightMode = Configuration.UI_MODE_NIGHT_NO
        choose(ThemeMode.Dark)
        assertShown(isDark = true)
    }

    @Test
    fun `System follows a change of the system's theme`() {
        repository.finishFirstRead(ThemeMode.System)
        show()
        assertShown(isDark = false)

        systemNightMode = Configuration.UI_MODE_NIGHT_YES
        composeRule.waitForIdle()

        assertShown(isDark = true)
    }

    @Test
    fun `a choice is applied at once, also back to System`() {
        repository.finishFirstRead(ThemeMode.System)
        show()

        choose(ThemeMode.Dark)
        assertShown(isDark = true)

        choose(ThemeMode.System)
        assertShown(isDark = false)
    }
}
