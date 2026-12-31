package dev.roozbahani.trailmetrics.seam

import android.graphics.BitmapFactory
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.uiautomator.By
import dev.roozbahani.trailmetrics.domain.model.ActivityRecord
import dev.roozbahani.trailmetrics.domain.model.UserProfile
import dev.roozbahani.trailmetrics.domain.repository.UserProfileRepository
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.runBlocking
import org.junit.After
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.koin.core.context.loadKoinModules
import org.koin.dsl.module
import java.io.File
import kotlin.test.assertEquals
import kotlin.test.assertNotNull

/**
 * Where the route is in the picture that Save stores: the History card shows the part around the picture's middle
 * (design/history/spec.md). Not provable on the JVM: what a camera move does under the map's padding is the Maps SDK's
 * own rule.
 */
@RunWith(AndroidJUnit4::class)
class FinishPictureTest {

    @get:Rule
    val fakeEdges = FakeEdgesRule()

    private val map = RestoredTrackingMap(fakeEdges)
    private var picture: File? = null

    /** Without a weight nothing is saved. */
    @Before
    fun saveProfile() = loadKoinModules(module { single<UserProfileRepository> { SavedProfile() } })

    @After
    fun endSessionAndDeletePicture() {
        picture?.delete()
        map.close()
    }

    @Test
    fun routeIsInTheMiddleWhenSavedIn2D() = assertRouteInTheMiddle(isTilted = false)

    @Test
    fun routeIsInTheMiddleWhenSavedIn3D() = assertRouteInTheMiddle(isTilted = true)

    private fun assertRouteInTheMiddle(isTilted: Boolean) = map.open(isLandscape = false, areAnimationsOn = true) {
        map.resume()
        if (isTilted) map.switchTo("3D")
        map.settledLocation("before Stop")

        map.waitFor(By.text("Stop"), "no Stop").click()
        map.waitFor(By.text("Save"), "no Save on the stop sheet").click()
        map.waitUntil("nothing was saved") { savedActivity() != null }

        val file = File(assertNotNull(savedActivity()?.snapshotFilePath, "saved without a picture"))
        picture = file
        val bitmap = assertNotNull(BitmapFactory.decodeFile(file.path), "no picture in the file")
        // The picture has a lower density than the screen: read as one that is as wide in dp.
        val density = bitmap.width / map.widthDp()
        // The session ends in the middle of the height of its line, which runs from west to east.
        val location = assertNotNull(
            ScreenPixels(bitmap, density).locationShape(dark = false),
            "no location in the picture"
        )
        assertEquals(
            bitmap.height / density / 2,
            location.center.y,
            RestoredTrackingMap.TOLERANCE_DP,
            "the route is not in the middle of the picture's height (dp)"
        )
    }

    private fun savedActivity(): ActivityRecord? = runBlocking {
        val history = fakeEdges.edges.activityHistory
        history.observeActivities().first().firstOrNull()?.let { history.getActivity(it.id) }
    }

    private class SavedProfile : UserProfileRepository {
        override suspend fun getUserProfile(): UserProfile = UserProfile(weightKg = 70.0)

        override suspend fun saveUserProfile(userProfile: UserProfile) = Unit
    }
}
