package dev.roozbahani.trailmetrics

import android.content.Intent
import android.os.Bundle
import android.view.View
import android.view.ViewTreeObserver
import android.widget.Toast
import androidx.activity.ComponentActivity
import androidx.activity.SystemBarStyle
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.animation.fadeIn
import androidx.compose.foundation.layout.Box
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInHorizontally
import androidx.compose.animation.slideOutHorizontally
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.MutableState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.testTagsAsResourceId
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.booleanResource
import androidx.core.graphics.drawable.toDrawable
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.navigation.NavHostController
import androidx.navigation.NavDestination.Companion.hasRoute
import androidx.navigation.compose.NavHost
import androidx.navigation.compose.composable
import androidx.navigation.compose.rememberNavController
import androidx.navigation.toRoute
import dev.roozbahani.trailmetrics.core.navigation.AppRoute
import dev.roozbahani.trailmetrics.data.tracking.StopTrackingAuthorization
import dev.roozbahani.trailmetrics.data.tracking.TrackingService
import dev.roozbahani.trailmetrics.domain.model.Coordinates
import dev.roozbahani.trailmetrics.feature.history.DetailsRoot
import dev.roozbahani.trailmetrics.feature.history.HistoryRoot
import dev.roozbahani.trailmetrics.feature.route.RouteRoot
import dev.roozbahani.trailmetrics.feature.tracking.TrackingRoot
import dev.roozbahani.trailmetrics.navigation.CoordinatesNavType
import dev.roozbahani.trailmetrics.navigation.PlannedRoutePointsNavType
import dev.roozbahani.trailmetrics.navigation.TrailMetricsBottomBar
import dev.roozbahani.trailmetrics.navigation.navigateToTab
import kotlin.reflect.typeOf
import kotlinx.coroutines.flow.Flow
import org.koin.androidx.compose.koinViewModel

/**
 * The app's only Activity. Koin does not construct it, so it resolves nothing from Koin: everything it needs from
 * the graph is resolved in the composition root, by the ViewModel that [TrailMetricsRoot] gets with `koinViewModel()`.
 */
class MainActivity : ComponentActivity() {

    private companion object {
        const val KEY_DISCARD_SESSION_REQUESTED = "discardSessionRequested"
        const val KEY_STOP_TRACKING_REQUESTED = "stopTrackingRequested"

        // For the navigation bar of API 26 to 28, which has no contrast protection of its own.
        const val NAVIGATION_BAR_SCRIM_ALPHA = 0.9f
    }

    // Set when the tracking notification's Stop action launches/resumes this Activity —
    // read once by TrailMetricsNavHost to pop back to Route, matching what tapping Stop
    // inside TrackingScreen already does.
    internal val stopTrackingRequested: MutableState<Boolean> = mutableStateOf(false)

    // Set with stopTrackingRequested: the composition root forwards it once to SavedSessionOfferViewModel, which
    // discards the session in the application scope.
    internal val discardSessionRequested: MutableState<Boolean> = mutableStateOf(false)

    // Set when the notification's body opens this Activity: the nav host then goes to the live session.
    internal val openTrackingRequested: MutableState<Boolean> = mutableStateOf(false)

    private var isThemeShown = false

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        // A recreated Activity (rotation) still holds the intent of the first launch: Stop is not replayed. A request
        // the composition root had not forwarded yet (the Activity was recreated before its first composition) is
        // taken from the saved state instead, so the discard is not lost.
        if (savedInstanceState == null) {
            handleStopTrackingIntent(intent)
        } else {
            discardSessionRequested.value = savedInstanceState.getBoolean(KEY_DISCARD_SESSION_REQUESTED)
            stopTrackingRequested.value = savedInstanceState.getBoolean(KEY_STOP_TRACKING_REQUESTED)
        }
        holdFirstFrame()
        setContent {
            AppTheme(onThemeShown = ::applyThemeToWindow) {
                // In the benchmark build type only (R.bool.test_tags_as_resource_ids), test tags are resource ids for
                // UI Automator, which the benchmark module waits on (the Route map's loaded tag,
                // docs/performance/android-first-map-frame.md); the release build does not expose them.
                val exposesTestTags = booleanResource(R.bool.test_tags_as_resource_ids)
                Box(modifier = Modifier.semantics { testTagsAsResourceId = exposesTestTags }) {
                    TrailMetricsRoot(
                        stopTrackingRequested = stopTrackingRequested,
                        discardSessionRequested = discardSessionRequested,
                        openTrackingRequested = openTrackingRequested
                    )
                }
            }
        }
    }

    /**
     * Keeps the launch window on screen until the content is composed in its theme, so no frame shows the wrong one. A
     * cancelled draw is only tried again in the next frame: the main thread stays free while the choice is read.
     */
    private fun holdFirstFrame() {
        val content: View = findViewById(android.R.id.content)
        content.viewTreeObserver.addOnPreDrawListener(
            object : ViewTreeObserver.OnPreDrawListener {
                override fun onPreDraw(): Boolean {
                    if (isThemeShown) content.viewTreeObserver.removeOnPreDrawListener(this)
                    return isThemeShown
                }
            }
        )
    }

    /** The system draws the bars and the window behind the content, and both follow its own theme until told. */
    private fun applyThemeToWindow(isDark: Boolean, background: Color) {
        isThemeShown = true
        window.setBackgroundDrawable(background.toArgb().toDrawable())
        val statusBarScrim = background.copy(alpha = 0f).toArgb()
        val navigationBarScrim = background.copy(alpha = NAVIGATION_BAR_SCRIM_ALPHA).toArgb()
        // `auto` with the app's own answer, not `light` or `dark`: those turn off the system's contrast protection.
        enableEdgeToEdge(
            statusBarStyle = SystemBarStyle.auto(statusBarScrim, statusBarScrim) { isDark },
            navigationBarStyle = SystemBarStyle.auto(navigationBarScrim, navigationBarScrim) { isDark }
        )
    }

    override fun onSaveInstanceState(outState: Bundle) {
        super.onSaveInstanceState(outState)
        outState.putBoolean(KEY_DISCARD_SESSION_REQUESTED, discardSessionRequested.value)
        outState.putBoolean(KEY_STOP_TRACKING_REQUESTED, stopTrackingRequested.value)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        handleStopTrackingIntent(intent)
        if (intent.action == TrackingService.ACTION_OPEN_TRACKING) openTrackingRequested.value = true
    }

    // The Activity only decides whether the intent is the notification's Stop. The discard and the navigation back
    // to Route are both forwarded to Compose: the discard through `discardSessionRequested` to
    // SavedSessionOfferViewModel, which runs it in the application scope (the Activity may be recreated or gone
    // before the stored session is cleared), the navigation through `stopTrackingRequested`.
    //
    // This Activity is exported (it is the launcher), so the action alone proves nothing: any app can send it.
    // Only the notification's own Stop carries the secret of StopTrackingAuthorization.
    private fun handleStopTrackingIntent(intent: Intent?) {
        val isStop = intent?.action == TrackingService.ACTION_STOP_TRACKING
        if (isStop && StopTrackingAuthorization.isAuthorized(intent)) {
            discardSessionRequested.value = true
            stopTrackingRequested.value = true
        }
    }
}

@Composable
private fun TrailMetricsRoot(
    stopTrackingRequested: MutableState<Boolean>,
    discardSessionRequested: MutableState<Boolean>,
    openTrackingRequested: MutableState<Boolean>,
    viewModel: SavedSessionOfferViewModel = koinViewModel()
) {
    val state: SavedSessionOfferState by viewModel.state.collectAsStateWithLifecycle()
    SavedSessionOfferEvents(viewModel.events)
    IntentRequestEffect(discardSessionRequested) { viewModel.onAction(SavedSessionOfferAction.DiscardSession) }
    IntentRequestEffect(openTrackingRequested) { viewModel.onAction(SavedSessionOfferAction.OpenLiveSession) }
    TrailMetricsNavHost(
        stopTrackingRequested = stopTrackingRequested,
        savedSessionOffer = state.offer,
        onSavedSessionOfferConsumed = { viewModel.onAction(SavedSessionOfferAction.OfferConsumed) }
    )
}

@Composable
internal fun SavedSessionOfferEvents(events: Flow<SavedSessionOfferEvent>) {
    val context = LocalContext.current
    LaunchedEffect(events) {
        events.collect { event ->
            when (event) {
                SavedSessionOfferEvent.RestoreFailed ->
                    Toast.makeText(context, R.string.saved_session_restore_failed, Toast.LENGTH_LONG).show()
                SavedSessionOfferEvent.DiscardFailed ->
                    Toast.makeText(context, R.string.saved_session_discard_failed, Toast.LENGTH_LONG).show()
            }
        }
    }
}

@Composable
fun TrailMetricsNavHost(
    stopTrackingRequested: MutableState<Boolean>,
    modifier: Modifier = Modifier,
    savedSessionOffer: AppRoute.Tracking? = null,
    onSavedSessionOfferConsumed: () -> Unit = {}
) {
    val navController: NavHostController = rememberNavController()

    NavHost(
        navController = navController,
        startDestination = AppRoute.RoutePlanning,
        modifier = modifier
    ) {
        composable<AppRoute.RoutePlanning> {
            RouteRoot(
                onStartTrackingClicked = { startPoint, plannedRoutePoints, selectedActivityType ->
                    navController.navigate(
                        AppRoute.Tracking(
                            startPoint,
                            plannedRoutePoints,
                            selectedActivityType
                        )
                    )
                },
                bottomBar = { TrailMetricsBottomBar(navController) }
            )
        }

        composable<AppRoute.Tracking>(
            typeMap = mapOf(
                typeOf<Coordinates>() to CoordinatesNavType,
                typeOf<List<Coordinates>>() to PlannedRoutePointsNavType,
            ),
            enterTransition = {
                slideInHorizontally(initialOffsetX = { fullWidth -> fullWidth }) + fadeIn()
            },
            exitTransition = {
                slideOutHorizontally(targetOffsetX = { fullWidth -> -fullWidth }) + fadeOut()
            },
            popEnterTransition = {
                slideInHorizontally(initialOffsetX = { fullWidth -> -fullWidth }) + fadeIn()
            },
            popExitTransition = {
                slideOutHorizontally(targetOffsetX = { fullWidth -> fullWidth }) + fadeOut()
            }
        ) { backStackEntry ->
            val route: AppRoute.Tracking = backStackEntry.toRoute()
            TrackingRoot(
                initialStartPoint = route.startPoint,
                plannedRoutePoints = route.plannedRoutePoints,
                activityType = route.selectedActivityType,
                onNavigateBack = { navController.popBackStack() }
            )
        }

        composable<AppRoute.History> {
            HistoryRoot(
                onActivityClicked = { activityId ->
                    navController.navigate(AppRoute.ActivityDetails(activityId))
                },
                onGoToRouteClicked = { navController.navigateToTab(AppRoute.RoutePlanning) },
                bottomBar = { TrailMetricsBottomBar(navController) }
            )
        }

        composable<AppRoute.ActivityDetails> { backStackEntry ->
            val route: AppRoute.ActivityDetails = backStackEntry.toRoute()
            DetailsRoot(
                activityId = route.activityId,
                onNavigateBack = { navController.popBackStack() },
                onOpenRoute = { navController.navigateToTab(AppRoute.RoutePlanning) }
            )
        }
    }
    // After the NavHost call, so a back stack that Android restored is already in place. Before the Stop
    // effect, which reads and resets the same flag.
    SavedSessionOfferEffect(
        navController = navController,
        offer = savedSessionOffer,
        stopTrackingRequested = stopTrackingRequested,
        onConsumed = onSavedSessionOfferConsumed
    )

    LaunchedEffect(stopTrackingRequested.value) {
        if (stopTrackingRequested.value) {
            navController.popBackStack(AppRoute.RoutePlanning, inclusive = false)
            stopTrackingRequested.value = false
        }
    }
}

/**
 * Navigates to the saved session once and consumes it. Nothing is navigated when the current destination
 * is already the Tracking screen (a back stack Android restored) or when the notification's Stop discards
 * the session in this launch; the offer is consumed all the same, so it is never navigated twice.
 */
@Composable
internal fun SavedSessionOfferEffect(
    navController: NavHostController,
    offer: AppRoute.Tracking?,
    stopTrackingRequested: MutableState<Boolean>,
    onConsumed: () -> Unit
) {
    LaunchedEffect(offer) {
        if (offer == null) return@LaunchedEffect
        val isOnTracking = navController.currentDestination?.hasRoute<AppRoute.Tracking>() == true
        if (!isOnTracking && !stopTrackingRequested.value) navController.navigate(offer)
        onConsumed()
    }
}

/**
 * Forwards a request that [MainActivity] took from an intent (open the live session, discard the session) once,
 * and resets it.
 */
@Composable
internal fun IntentRequestEffect(requested: MutableState<Boolean>, onRequest: () -> Unit) {
    LaunchedEffect(requested.value) {
        if (requested.value) {
            onRequest()
            requested.value = false
        }
    }
}
