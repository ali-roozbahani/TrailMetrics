package dev.roozbahani.trailmetrics.feature.route

import androidx.activity.ComponentActivity
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.assert
import androidx.compose.ui.test.assertHeightIsEqualTo
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertTouchHeightIsEqualTo
import androidx.compose.ui.test.getBoundsInRoot
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.width
import dev.roozbahani.trailmetrics.core.error.RouteUiError
import dev.roozbahani.trailmetrics.core.error.stringRes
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
 * The profile sheet's Appearance selector in [RouteRoot] with the real [RouteViewModel]
 * (`design/route/spec.md#route.profile-settings`): what it shows, when a choice is stored, and what Save and
 * closing the sheet do.
 */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE) // Without the native graphics the texts are not measured with a real font.
// A phone-sized screen, so the profile sheet opens fully and its Save button is on screen.
@Config(sdk = [35], qualifiers = "w411dp-h891dp")
class ProfileSheetThemeTest {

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

    @Test
    fun `the saved choice is selected`() {
        themeModeRepository.finishFirstRead(ThemeMode.Dark)

        openSheet().assertThemeSelected(ThemeMode.Dark)
    }

    @Test
    fun `a chosen theme is stored and selected at once and the sheet stays open`() {
        openSheet()
            .chooseTheme(ThemeMode.Dark)
            .assertThemeSelected(ThemeMode.Dark)
            .assertProfileSheetShown()

        assertEquals(listOf(ThemeMode.Dark), themeModeRepository.savedModes)
        assertEquals(emptyList(), userProfileRepository.savedProfiles)
    }

    @Test
    fun `with an empty weight Save is disabled whatever the theme`() {
        openSheet().assertSaveDisabled()

        ThemeMode.entries.forEach { robot.chooseTheme(it).assertThemeSelected(it).assertSaveDisabled() }
    }

    @Test
    fun `an invalid weight disables Save although the theme was changed`() {
        openSheet().chooseTheme(ThemeMode.Dark)

        listOf("abc", "0", "-3", " ", "").forEach { robot.enterWeight(it).assertSaveDisabled() }

        robot.enterWeight("70.5").assertSaveEnabled()
    }

    @Test
    fun `a typed weight stays when a theme is chosen and Save then writes the weight only`() {
        openSheet().enterWeight("70.5").chooseTheme(ThemeMode.Dark).assertWeightShown("70.5")
        assertEquals(emptyList(), userProfileRepository.savedProfiles)
        assertEquals(listOf(ThemeMode.Dark), themeModeRepository.savedModes)

        robot.clickSave().assertProfileSheetNotShown()

        assertEquals(listOf(UserProfile(weightKg = 70.5)), userProfileRepository.savedProfiles)
        assertEquals(listOf(ThemeMode.Dark), themeModeRepository.savedModes)
    }

    @Test
    fun `a valid weight with the theme unchanged saves the weight alone`() {
        openSheet().enterWeight("70.5").assertSaveEnabled().clickSave()

        assertEquals(listOf(UserProfile(weightKg = 70.5)), userProfileRepository.savedProfiles)
        assertEquals(emptyList(), themeModeRepository.savedModes)
    }

    @Test
    fun `a dismissed sheet keeps the chosen theme and discards the typed weight`() {
        openSheet().enterWeight("70.5").chooseTheme(ThemeMode.Dark)
            .dismissProfileSheet()
            .assertProfileSheetNotShown()

        assertEquals(listOf(ThemeMode.Dark), themeModeRepository.savedModes)
        assertEquals(emptyList(), userProfileRepository.savedProfiles)
        robot.clickProfileIcon().assertThemeSelected(ThemeMode.Dark).assertWeightShown("")
    }

    @Test
    fun `a failed theme write keeps the stored choice selected and announces the error in the sheet`() {
        themeModeRepository.setThemeModeFailure = IllegalStateException("disk full")

        openSheet().chooseTheme(ThemeMode.Dark)
            .assertProfileSheetShown()
            .assertThemeSelected(ThemeMode.System)
            .assertErrorAnnouncedInProfileSheet(RouteUiError.General.stringRes)
    }

    @Test
    fun `the error of a failed theme write goes away with the next choice`() {
        themeModeRepository.setThemeModeFailure = IllegalStateException("disk full")
        openSheet().chooseTheme(ThemeMode.Dark).assertMessageShown(RouteUiError.General.stringRes)

        themeModeRepository.setThemeModeFailure = null
        robot.chooseTheme(ThemeMode.Light)
            .assertThemeSelected(ThemeMode.Light)
            .assertMessageNotShown(RouteUiError.General.stringRes)
    }

    @Test
    fun `the error of a failed theme write is gone when the sheet is closed and opened again`() {
        themeModeRepository.setThemeModeFailure = IllegalStateException("disk full")
        openSheet().chooseTheme(ThemeMode.Dark).assertMessageShown(RouteUiError.General.stringRes)

        robot.dismissProfileSheet()
            .assertMessageNotShown(RouteUiError.General.stringRes)
            .clickProfileIcon()
            .assertProfileSheetShown()
            .assertMessageNotShown(RouteUiError.General.stringRes)
    }

    @Test
    fun `a weight that cannot be saved shows its error on the screen`() {
        userProfileRepository.saveUserProfileFailure = IllegalStateException("disk full")

        openSheet().enterWeight("70.5").clickSave()
            .assertProfileSheetNotShown()
            .assertMessageShown(RouteUiError.General.stringRes)
    }

    @Test
    fun `each segment is a 40 dp radio button with a touch area of 48 dp`() {
        openSheet()

        listOf(R.string.theme_mode_system, R.string.theme_mode_light, R.string.theme_mode_dark).forEach { label ->
            val segment = composeRule.onNodeWithText(composeRule.activity.getString(label))
            segment.assert(SemanticsMatcher.expectValue(SemanticsProperties.Role, Role.RadioButton))
                .assertHeightIsEqualTo(40.dp)
                .assertTouchHeightIsEqualTo(48.dp)
            assertTrue(segment.getBoundsInRoot().width >= 48.dp, "the segment is as wide as a touch area")
        }
    }

    @Test
    fun `the selector is between the weight field and Save`() {
        openSheet()

        fun top(label: Int) = composeRule.onNodeWithText(composeRule.activity.getString(label)).getBoundsInRoot().top
        val labels =
            listOf(R.string.label_weight_kg, R.string.label_appearance, R.string.theme_mode_dark, R.string.btn_save)
        val tops = labels.map(::top)
        assertEquals(tops.sorted(), tops)
    }

    @Test
    @Config(qualifiers = "w360dp-h640dp")
    fun `on a small phone the sheet opens with Save in sight`() {
        openSheet()

        composeRule.onNodeWithText(composeRule.activity.getString(R.string.btn_save)).assertIsDisplayed()
    }

    @Test
    @Config(qualifiers = "w640dp-h360dp-land")
    fun `on a landscape phone the sheet scrolls to Save`() {
        openSheet()

        composeRule.onNodeWithText(composeRule.activity.getString(R.string.btn_save))
            .performScrollTo()
            .assertIsDisplayed()
    }

    private companion object {
        val START = Coordinates(latitude = 52.52, longitude = 13.405)
    }
}
