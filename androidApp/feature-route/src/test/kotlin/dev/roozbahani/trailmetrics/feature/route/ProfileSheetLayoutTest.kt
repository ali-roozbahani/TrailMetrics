package dev.roozbahani.trailmetrics.feature.route

import androidx.activity.ComponentActivity
import androidx.compose.ui.test.assertHeightIsAtLeast
import androidx.compose.ui.test.getBoundsInRoot
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.unit.dp
import dev.roozbahani.trailmetrics.core.testing.FakeLocationRepository
import dev.roozbahani.trailmetrics.core.testing.FakeThemeModeRepository
import dev.roozbahani.trailmetrics.core.testing.FakeUserProfileRepository
import dev.roozbahani.trailmetrics.core.testing.noStreak
import dev.roozbahani.trailmetrics.domain.model.Coordinates
import dev.roozbahani.trailmetrics.domain.model.RouteError
import dev.roozbahani.trailmetrics.domain.model.ThemeMode
import dev.roozbahani.trailmetrics.domain.model.UserProfile
import dev.roozbahani.trailmetrics.domain.repository.ThemeModeRepository
import dev.roozbahani.trailmetrics.domain.repository.UserProfileRepository
import dev.roozbahani.trailmetrics.domain.usecase.GenerateClosedRouteUseCase
import dev.roozbahani.trailmetrics.domain.usecase.GetCurrentLocationUseCase
import dev.roozbahani.trailmetrics.feature.route.di.routeModule
import dev.roozbahani.trailmetrics.feature.route.fakes.FakeDirectionsRepository
import dev.roozbahani.trailmetrics.feature.route.fakes.inMemoryRouteDraftKeeper
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.test.TestCoroutineScheduler
import kotlinx.coroutines.test.UnconfinedTestDispatcher
import kotlinx.coroutines.test.resetMain
import kotlinx.coroutines.test.setMain
import org.junit.After
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.koin.core.context.startKoin
import org.koin.core.context.stopKoin
import org.koin.dsl.module
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode
import kotlin.test.assertEquals
import kotlin.test.assertTrue

/**
 * The Android profile sheet against `design/route/spec.md#route.profile-settings` in [RouteRoot] with the real
 * [RouteViewModel]: its texts as the spec writes them, the order of its parts (`design/route/index.html`), and Cancel,
 * which concerns the weight only. The Appearance selector itself is [ProfileSheetThemeTest]'s.
 */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE) // Without the native graphics the texts are not measured with a real font.
// A phone-sized screen, so the profile sheet opens fully and its buttons are on screen.
@Config(sdk = [35], qualifiers = "w411dp-h891dp")
class ProfileSheetLayoutTest {

    @get:Rule
    val composeRule = createAndroidComposeRule<ComponentActivity>()

    private val testScheduler = TestCoroutineScheduler()
    private val userProfileRepository = FakeUserProfileRepository()
    private val themeModeRepository = FakeThemeModeRepository(ThemeMode.System)
    private val robot = RouteScreenRobot(composeRule)

    @OptIn(ExperimentalCoroutinesApi::class) // setMain/UnconfinedTestDispatcher have no stable replacement
    @Before
    fun setUp() {
        Dispatchers.setMain(UnconfinedTestDispatcher(testScheduler))
        startKoin {
            modules(
                routeModule,
                repeatRouteModule(),
                module {
                    single<UserProfileRepository> { userProfileRepository }
                    single<ThemeModeRepository> { themeModeRepository }
                    factory { GetCurrentLocationUseCase(FakeLocationRepository(Result.success(START))) }
                    factory {
                        GenerateClosedRouteUseCase(
                            FakeDirectionsRepository(Result.failure(RouteError.LocationUnavailable()))
                        )
                    }
                    single { inMemoryRouteDraftKeeper(testScheduler) }
                    factory { noStreak() }
                }
            )
        }
    }

    @OptIn(ExperimentalCoroutinesApi::class) // resetMain has no stable replacement
    @After
    fun tearDown() {
        stopKoin()
        Dispatchers.resetMain()
    }

    private fun openSheet() = robot.setContent().clickProfileIcon().assertProfileSheetShown()

    private fun node(text: String) = composeRule.onNodeWithText(text, useUnmergedTree = true)

    @Test
    fun `the sheet shows the spec's texts`() {
        openSheet()

        SPEC_TEXTS.forEach { node(it).assertExists() }
    }

    @Test
    fun `the parts follow the spec's order and Cancel stands left of Save at the end`() {
        openSheet()

        val tops = SPEC_TEXTS.dropLast(1).map { node(it).getBoundsInRoot().top }
        assertEquals(tops.sorted(), tops, "title, weight, helper, Appearance, Privacy Policy, Cancel: $tops")
        val cancel = node(CANCEL).getBoundsInRoot()
        val save = node(SAVE).getBoundsInRoot()
        assertEquals(cancel.top, save.top, "Cancel and Save are in one row")
        assertTrue(cancel.right <= save.left, "Cancel is left of Save")
        assertTrue(save.right > node(TITLE).getBoundsInRoot().right, "the buttons end at the sheet's end")
    }

    @Test
    fun `Cancel discards a typed weight and keeps a chosen theme`() {
        openSheet().enterWeight("70.5").chooseTheme(ThemeMode.Dark)
            .clickCancel()
            .assertProfileSheetNotShown()

        assertEquals(emptyList(), userProfileRepository.savedProfiles)
        assertEquals(listOf(ThemeMode.Dark), themeModeRepository.savedModes)
        robot.clickProfileIcon().assertThemeSelected(ThemeMode.Dark).assertWeightShown("")
    }

    @Test
    fun `Cancel keeps a saved weight as it was`() {
        userProfileRepository.userProfile = UserProfile(weightKg = 64.0)
        openSheet().assertWeightShown("64.0").enterWeight("80").clickCancel()

        assertEquals(emptyList(), userProfileRepository.savedProfiles)
        robot.clickProfileIcon().assertWeightShown("64.0")
    }

    @Test
    fun `the Privacy Policy row is a 48 dp touch target`() {
        openSheet()

        composeRule.onNodeWithText(PRIVACY_POLICY).assertHeightIsAtLeast(48.dp)
    }

    private companion object {
        val START = Coordinates(latitude = 52.52, longitude = 13.405)
        const val TITLE = "Profile and settings"
        const val CANCEL = "Cancel"
        const val SAVE = "Save"
        const val PRIVACY_POLICY = "Privacy Policy"

        /** In the order of the sheet, top to bottom; Save last, in the row of Cancel. */
        val SPEC_TEXTS = listOf(
            TITLE,
            "Weight (kg)",
            "Used to estimate calories.",
            "Appearance",
            PRIVACY_POLICY,
            CANCEL,
            SAVE
        )
    }
}
