package dev.roozbahani.trailmetrics.data.settings

import android.content.Context
import android.content.SharedPreferences
import androidx.test.core.app.ApplicationProvider
import dev.roozbahani.trailmetrics.data.common.KeyValueStorage
import dev.roozbahani.trailmetrics.data.fakes.FakeLogger
import dev.roozbahani.trailmetrics.domain.model.ThemeMode
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.async
import kotlinx.coroutines.launch
import kotlinx.coroutines.test.TestScope
import kotlinx.coroutines.test.runTest
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import kotlin.test.assertEquals
import kotlin.test.assertIs
import kotlin.test.assertNull
import kotlin.test.assertTrue

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [35])
class ThemeModeRepositoryImplTest {

    private lateinit var prefs: SharedPreferences
    private lateinit var storage: HookedSharedPreferences
    private val io = ManualDispatcher()
    private val logger = FakeLogger()

    @Before
    fun setup() {
        val context: Context = ApplicationProvider.getApplicationContext()
        prefs = context.getSharedPreferences("test_prefs", Context.MODE_PRIVATE)
        storage = HookedSharedPreferences(prefs)
    }

    @Test
    fun `themeMode is null until the first read ran on the IO dispatcher and then System when nothing is stored`() =
        runTest {
            var reads = 0
            storage.afterRead = { reads++ }

            val repository = createRepository()
            testScheduler.runCurrent()
            assertNull(repository.themeMode.value)
            assertEquals(0, reads, "read outside the I/O dispatcher")

            io.runPending()
            assertEquals(ThemeMode.System, repository.themeMode.value)
            assertEquals(1, reads)
            assertTrue(logger.errorMessages.isEmpty(), "nothing stored is not an error: ${logger.errorMessages}")
        }

    @Test
    fun `each chosen mode is read again by a new instance`() = runTest {
        ThemeMode.entries.forEach { mode ->
            val repository = createRepository()
            launch(start = CoroutineStart.UNDISPATCHED) { repository.setThemeMode(mode) }
            io.runPending()
            assertEquals(mode, repository.themeMode.value)

            val next = createRepository()
            io.runPending()
            assertEquals(mode, next.themeMode.value)
        }
        assertTrue(logger.errorMessages.isEmpty(), "${logger.errorMessages}")
    }

    // Literals on purpose: a renamed mode or key would lose the choice of everyone who has made one.
    @Test
    fun `the names in storage stay readable`() = runTest {
        mapOf("System" to ThemeMode.System, "Light" to ThemeMode.Light, "Dark" to ThemeMode.Dark)
            .forEach { (stored, mode) ->
                prefs.edit().putString(KEY, stored).apply()

                val repository = createRepository()
                io.runPending()

                assertEquals(mode, repository.themeMode.value)
            }
    }

    @Test
    fun `an unknown stored value is System and is logged without the value`() = runTest {
        listOf("Sepia", "dark", "").forEach { stored ->
            logger.errorMessages.clear()
            prefs.edit().putString(KEY, stored).apply()

            val repository = createRepository()
            io.runPending()

            assertEquals(ThemeMode.System, repository.themeMode.value)
            assertEquals(listOf("The stored theme mode is unknown"), logger.errorMessages)
        }
    }

    @Test
    fun `storage that throws on the first read gives System and one log line with the exception's class only`() =
        runTest {
            storage.afterRead = { throw IllegalStateException("holds the stored text") }

            val repository = createRepository()
            io.runPending()

            assertEquals(ThemeMode.System, repository.themeMode.value)
            assertEquals(
                listOf("Reading the stored theme mode failed: IllegalStateException"),
                logger.errorMessages
            )
        }

    @Test
    fun `a failed write reaches the caller and leaves themeMode and the stored mode`() = runTest {
        prefs.edit().putString(KEY, "Light").apply()
        val repository = createRepository()
        io.runPending()
        storage.beforeWrite = { throw IllegalStateException("test: the disk is full") }

        val outcome = async(start = CoroutineStart.UNDISPATCHED) {
            runCatching { repository.setThemeMode(ThemeMode.Dark) }
        }
        io.runPending()

        assertIs<IllegalStateException>(outcome.await().exceptionOrNull())
        assertEquals(ThemeMode.Light, repository.themeMode.value)
        assertEquals("Light", prefs.getString(KEY, null))
    }

    @Test
    fun `a mode set while the first read is running wins over what that read returns`() = runTest {
        prefs.edit().putString(KEY, "Light").apply()
        val repository = createRepository()
        var modeDuringRead: ThemeMode? = null
        storage.afterRead = {
            launch(start = CoroutineStart.UNDISPATCHED) { repository.setThemeMode(ThemeMode.Dark) }
            io.runPending()
            modeDuringRead = repository.themeMode.value
        }

        io.runPending()

        assertEquals(ThemeMode.Dark, modeDuringRead, "the choice waited for the read")
        assertEquals(ThemeMode.Dark, repository.themeMode.value, "the late read overwrote the choice")
        assertEquals("Dark", prefs.getString(KEY, null))
    }

    @Test
    fun `two modes set at the same time leave storage and themeMode equal`() = runTest {
        val repository = createRepository()
        io.runPending()
        storage.afterWrite = {
            storage.afterWrite = {}
            launch(start = CoroutineStart.UNDISPATCHED) { repository.setThemeMode(ThemeMode.Dark) }
            io.runPending()
        }

        launch(start = CoroutineStart.UNDISPATCHED) { repository.setThemeMode(ThemeMode.Light) }
        io.runPending()
        testScheduler.runCurrent()
        io.runPending()

        assertEquals("Dark", prefs.getString(KEY, null))
        assertEquals(ThemeMode.Dark, repository.themeMode.value)
    }

    @Test
    fun `a caller cancelled during the write leaves storage and themeMode equal`() = runTest {
        val repository = createRepository()
        io.runPending()
        val call = launch(start = CoroutineStart.UNDISPATCHED) { repository.setThemeMode(ThemeMode.Dark) }
        storage.afterWrite = { call.cancel() }

        io.runPending()
        call.join()

        assertTrue(call.isCancelled, "the cancellation was swallowed")
        assertEquals("Dark", prefs.getString(KEY, null))
        assertEquals(ThemeMode.Dark, repository.themeMode.value)
    }

    @Test
    fun `the stored user profile is untouched`() = runTest {
        val profile = """{"weightKg":70.5}"""
        prefs.edit().putString("user_profile", profile).apply()
        val repository = createRepository()

        launch(start = CoroutineStart.UNDISPATCHED) { repository.setThemeMode(ThemeMode.Dark) }
        io.runPending()

        assertEquals(mapOf<String, Any?>("user_profile" to profile, KEY to "Dark"), prefs.all.toMap())
    }

    private fun TestScope.createRepository() =
        ThemeModeRepositoryImpl(KeyValueStorage(storage), io, logger, backgroundScope)

    private companion object {
        const val KEY = "theme_mode"
    }
}
