package dev.roozbahani.trailmetrics.data.settings

import dev.roozbahani.trailmetrics.data.common.KeyValueStorage
import dev.roozbahani.trailmetrics.domain.model.ThemeMode
import dev.roozbahani.trailmetrics.domain.util.Logger
import kotlinx.coroutines.test.StandardTestDispatcher
import kotlinx.coroutines.test.TestScope
import kotlinx.coroutines.test.runTest
import platform.Foundation.NSUserDefaults
import kotlin.test.AfterTest
import kotlin.test.BeforeTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull

/**
 * The stored-value cases of the Android host test, on the real [KeyValueStorage] (NSUserDefaults). NSUserDefaults
 * cannot be made to throw, so the failing reads and writes are tested on Android only.
 */
class ThemeModeRepositoryImplIosTest {

    private val defaults = NSUserDefaults.standardUserDefaults
    private val logger = RecordingLogger()

    @BeforeTest
    fun clear() = KEYS.forEach { defaults.removeObjectForKey(it) }

    @AfterTest
    fun cleanUp() = KEYS.forEach { defaults.removeObjectForKey(it) }

    @Test
    fun `themeMode is null until the first read and then System when nothing is stored`() = runTest {
        val repository = createRepository()
        assertNull(repository.themeMode.value)

        testScheduler.runCurrent()

        assertEquals(ThemeMode.System, repository.themeMode.value)
        assertEquals(emptyList(), logger.errors)
    }

    @Test
    fun `each chosen mode is read again by a new instance`() = runTest {
        ThemeMode.entries.forEach { mode ->
            createRepository().setThemeMode(mode)

            val next = createRepository()
            testScheduler.runCurrent()

            assertEquals(mode, next.themeMode.value)
            assertEquals(mode.name, defaults.stringForKey(KEY))
        }
    }

    @Test
    fun `an unknown stored value is System and is logged without the value`() = runTest {
        listOf("Sepia", "dark", "").forEach { stored ->
            logger.errors.clear()
            defaults.setObject(stored, KEY)

            val repository = createRepository()
            testScheduler.runCurrent()

            assertEquals(ThemeMode.System, repository.themeMode.value)
            assertEquals(listOf("The stored theme mode is unknown"), logger.errors)
        }
    }

    @Test
    fun `the stored user profile is untouched`() = runTest {
        val profile = """{"weightKg":70.5}"""
        defaults.setObject(profile, PROFILE_KEY)

        createRepository().setThemeMode(ThemeMode.Dark)

        assertEquals(profile, defaults.stringForKey(PROFILE_KEY))
    }

    private fun TestScope.createRepository() =
        ThemeModeRepositoryImpl(KeyValueStorage(), StandardTestDispatcher(testScheduler), logger, backgroundScope)

    private class RecordingLogger : Logger {
        val errors = mutableListOf<String>()

        override fun debug(tag: String, message: String) = Unit

        override fun error(tag: String, message: String) {
            errors += message
        }
    }

    private companion object {
        const val KEY = "theme_mode"
        const val PROFILE_KEY = "user_profile"
        val KEYS = listOf(KEY, PROFILE_KEY)
    }
}
