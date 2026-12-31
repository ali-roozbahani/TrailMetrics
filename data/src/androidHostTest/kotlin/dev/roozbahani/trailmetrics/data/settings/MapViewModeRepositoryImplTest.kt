package dev.roozbahani.trailmetrics.data.settings

import android.content.Context
import android.content.SharedPreferences
import androidx.test.core.app.ApplicationProvider
import dev.roozbahani.trailmetrics.data.common.KeyValueStorage
import dev.roozbahani.trailmetrics.data.fakes.FakeLogger
import dev.roozbahani.trailmetrics.domain.model.MapViewMode
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.async
import kotlinx.coroutines.launch
import kotlinx.coroutines.test.TestScope
import kotlinx.coroutines.test.runTest
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import kotlin.test.assertEquals
import kotlin.test.assertIs
import kotlin.test.assertNull
import kotlin.test.assertTrue

/** The orders of reads and writes are [StoredChoice]'s, shared with the theme: [ThemeModeRepositoryImplTest]. */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [35])
class MapViewModeRepositoryImplTest {

    private val prefs: SharedPreferences = ApplicationProvider.getApplicationContext<Context>()
        .getSharedPreferences("test_prefs", Context.MODE_PRIVATE)
    private val storage = HookedSharedPreferences(prefs)
    private val io = ManualDispatcher()
    private val logger = FakeLogger()

    @Test
    fun `mapViewMode is null until the first read ran and then 3D when nothing is stored`() = runTest {
        val repository = createRepository()
        testScheduler.runCurrent()
        assertNull(repository.mapViewMode.value)

        io.runPending()

        assertEquals(MapViewMode.ThreeD, repository.mapViewMode.value)
        assertTrue(logger.errorMessages.isEmpty(), "nothing stored is not an error: ${logger.errorMessages}")
    }

    @Test
    fun `each chosen view is read again by a new instance`() = runTest {
        MapViewMode.entries.forEach { mode ->
            val repository = createRepository()
            launch(start = CoroutineStart.UNDISPATCHED) { repository.setMapViewMode(mode) }
            io.runPending()
            assertEquals(mode, repository.mapViewMode.value)

            val next = createRepository()
            io.runPending()
            assertEquals(mode, next.mapViewMode.value)
        }
    }

    // Literals on purpose: a renamed view or key would lose the choice of everyone who has made one.
    @Test
    fun `the names in storage stay readable`() = runTest {
        mapOf("TwoD" to MapViewMode.TwoD, "ThreeD" to MapViewMode.ThreeD).forEach { (stored, mode) ->
            prefs.edit().putString(KEY, stored).apply()

            val repository = createRepository()
            io.runPending()

            assertEquals(mode, repository.mapViewMode.value)
        }
    }

    @Test
    fun `an unknown stored value is 3D and is logged without the value`() = runTest {
        prefs.edit().putString(KEY, "Satellite").apply()

        val repository = createRepository()
        io.runPending()

        assertEquals(MapViewMode.ThreeD, repository.mapViewMode.value)
        assertEquals(listOf("The stored map view mode is unknown"), logger.errorMessages)
    }

    @Test
    fun `storage that throws on the first read gives 3D and one log line with the exception's class only`() = runTest {
        storage.afterRead = { throw IllegalStateException("holds the stored text") }

        val repository = createRepository()
        io.runPending()

        assertEquals(MapViewMode.ThreeD, repository.mapViewMode.value)
        assertEquals(
            listOf("Reading the stored map view mode failed: IllegalStateException"),
            logger.errorMessages
        )
    }

    @Test
    fun `a failed write reaches the caller and leaves the view`() = runTest {
        val repository = createRepository()
        io.runPending()
        storage.beforeWrite = { throw IllegalStateException("test: the disk is full") }

        val outcome = async(start = CoroutineStart.UNDISPATCHED) {
            runCatching { repository.setMapViewMode(MapViewMode.TwoD) }
        }
        io.runPending()

        assertIs<IllegalStateException>(outcome.await().exceptionOrNull())
        assertEquals(MapViewMode.ThreeD, repository.mapViewMode.value)
        assertNull(prefs.getString(KEY, null))
    }

    @Test
    fun `the stored theme is untouched`() = runTest {
        prefs.edit().putString("theme_mode", "Dark").apply()
        val repository = createRepository()

        launch(start = CoroutineStart.UNDISPATCHED) { repository.setMapViewMode(MapViewMode.ThreeD) }
        io.runPending()

        assertEquals(mapOf<String, Any?>("theme_mode" to "Dark", KEY to "ThreeD"), prefs.all.toMap())
    }

    private fun TestScope.createRepository() =
        MapViewModeRepositoryImpl(KeyValueStorage(storage), io, logger, backgroundScope)

    private companion object {
        const val KEY = "map_view_mode"
    }
}
