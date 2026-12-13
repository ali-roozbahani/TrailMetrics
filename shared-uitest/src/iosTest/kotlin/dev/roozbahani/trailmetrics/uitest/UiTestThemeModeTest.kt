package dev.roozbahani.trailmetrics.uitest

import dev.roozbahani.trailmetrics.data.di.themeModeModule
import dev.roozbahani.trailmetrics.domain.model.ThemeMode
import dev.roozbahani.trailmetrics.shared.di.KoinHelper
import kotlinx.coroutines.flow.filterNotNull
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.test.runTest
import org.koin.core.context.loadKoinModules
import org.koin.core.context.stopKoin
import kotlin.test.AfterTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith

/** The theme a launch starts with, on the real user defaults for the two production scenarios. */
class UiTestThemeModeTest {

    @AfterTest
    fun tearDown() {
        // A failed test leaves its launch running.
        stopKoin()
        // The simulator keeps the user defaults after the run.
        doInitKoinIosForUiTest(UiTestScenario.ThemeInUserDefaults)
        endProcess()
    }

    @Test
    fun `every scenario on the in-memory theme starts at System whatever an earlier launch chose`() = runTest {
        UiTestScenario.entries.filter { it.productionThemeMode == null }.forEach { scenario ->
            val chosen = ThemeMode.entries.last { it != ThemeMode.System && it != scenario.unstorableTheme }
            assertEquals(ThemeMode.System, launchAndReadTheme(scenario), "$scenario")
            KoinHelper().themeModeRepository.setThemeMode(chosen)
            assertEquals(chosen, KoinHelper().themeModeRepository.themeMode.value, "$scenario: chosen")
            endProcess()
        }
    }

    @Test
    fun `FailedThemeWrite throws for Dark and leaves the theme and no other scenario does`() = runTest {
        assertEquals(
            listOf(UiTestScenario.FailedThemeWrite),
            UiTestScenario.entries.filter { it.unstorableTheme != null }
        )
        launchAndReadTheme(UiTestScenario.FailedThemeWrite)
        val repository = KoinHelper().themeModeRepository
        repository.setThemeMode(ThemeMode.Light)

        assertFailsWith<UiTestThemeWriteFailedException> { repository.setThemeMode(ThemeMode.Dark) }

        assertEquals(ThemeMode.Light, repository.themeMode.value)
        endProcess()
    }

    // Fails when the key that the seam clears is not the one the production repository writes: the last launch then
    // still reads Dark.
    @Test
    fun `a chosen theme is read by StoredTheme and cleared by the next ThemeInUserDefaults`() = runTest {
        assertEquals(ThemeMode.System, launchAndReadTheme(UiTestScenario.ThemeInUserDefaults))
        KoinHelper().themeModeRepository.setThemeMode(ThemeMode.Dark)
        endProcess()

        assertEquals(ThemeMode.Dark, launchAndReadTheme(UiTestScenario.StoredTheme), "the relaunch")
        endProcess()
        assertEquals(ThemeMode.Dark, launchAndReadTheme(UiTestScenario.StoredTheme), "a second relaunch")
        endProcess()

        assertEquals(ThemeMode.System, launchAndReadTheme(UiTestScenario.ThemeInUserDefaults), "not cleared")
        endProcess()
    }

    /**
     * Ends a launch as the end of its process would. `stopKoin()` drops only the instances of the bindings in effect,
     * so without its own binding put back, the production repository would stay cached in [themeModeModule] and the
     * next launch of this test would get it again, with its old value.
     */
    private fun endProcess() {
        loadKoinModules(themeModeModule)
        stopKoin()
    }

    /** Waits for the first read, which runs on the production dispatchers. */
    private suspend fun launchAndReadTheme(scenario: UiTestScenario): ThemeMode {
        doInitKoinIosForUiTest(scenario)
        return KoinHelper().themeModeRepository.themeMode.filterNotNull().first()
    }
}
