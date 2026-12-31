package dev.roozbahani.trailmetrics.feature.tracking

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.content.res.Configuration
import android.graphics.Bitmap
import android.os.Build
import android.provider.Settings
import androidx.activity.compose.BackHandler
import androidx.activity.compose.LocalActivity
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.SizeTransform
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.snap
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInVertically
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.asPaddingValues
import androidx.compose.foundation.layout.calculateEndPadding
import androidx.compose.foundation.layout.calculateStartPadding
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.systemBars
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.SnackbarDuration
import androidx.compose.material3.SnackbarHostState
import androidx.compose.material3.SnackbarResult
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.SideEffect
import androidx.compose.runtime.State
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.keepScreenOn
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.tooling.preview.Preview
import androidx.compose.ui.unit.DpSize
import androidx.compose.ui.unit.IntRect
import androidx.compose.ui.unit.IntSize
import androidx.core.content.ContextCompat
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LifecycleStartEffect
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.repeatOnLifecycle
import androidx.lifecycle.withResumed
import androidx.lifecycle.withStarted
import com.google.android.gms.maps.GoogleMap
import com.google.maps.android.compose.MapEffect
import com.google.maps.android.compose.MapsComposeExperimentalApi
import dev.roozbahani.trailmetrics.core.designsystem.component.ZoomButtons
import dev.roozbahani.trailmetrics.core.designsystem.theme.TrailMetricsTheme
import dev.roozbahani.trailmetrics.core.designsystem.theme.TrailSpacing
import dev.roozbahani.trailmetrics.core.error.stringRes
import dev.roozbahani.trailmetrics.core.map.CurrentLocationMarker
import dev.roozbahani.trailmetrics.core.map.RoutePolyline
import dev.roozbahani.trailmetrics.core.map.RoutePolylines
import dev.roozbahani.trailmetrics.core.map.TrailGoogleMap
import dev.roozbahani.trailmetrics.core.map.TrailMapControls
import dev.roozbahani.trailmetrics.core.ui.permission.rememberLocationPermissionRequest
import dev.roozbahani.trailmetrics.domain.model.ActivityType
import dev.roozbahani.trailmetrics.domain.model.Coordinates
import dev.roozbahani.trailmetrics.domain.model.MapViewMode
import dev.roozbahani.trailmetrics.domain.model.RouteProgress
import dev.roozbahani.trailmetrics.domain.model.TrackingMetrics
import dev.roozbahani.trailmetrics.domain.model.TrackingState
import dev.roozbahani.trailmetrics.domain.route.DrawnPath
import dev.roozbahani.trailmetrics.feature.tracking.di.snapshotDispatcherQualifier
import dev.roozbahani.trailmetrics.feature.tracking.util.MapPadding
import dev.roozbahani.trailmetrics.feature.tracking.util.finishSnapshot
import dev.roozbahani.trailmetrics.feature.tracking.util.finishSnapshotBox
import dev.roozbahani.trailmetrics.feature.tracking.util.saveSnapshotToFile
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.launch
import org.koin.androidx.compose.koinViewModel
import org.koin.compose.koinInject
import org.koin.core.parameter.parametersOf

@Composable
fun TrackingRoot(
    initialStartPoint: Coordinates,
    plannedRoutePoints: List<Coordinates>,
    activityType: ActivityType,
    onNavigateBack: () -> Unit
) {
    val snapshotDispatcher: CoroutineDispatcher = koinInject(snapshotDispatcherQualifier)
    val viewModel: TrackingViewModel = koinViewModel(parameters = {
        parametersOf(
            activityType,
            plannedRoutePoints,
            initialStartPoint
        )
    })
    val state: TrackingScreenState by viewModel.state.collectAsStateWithLifecycle()
    // Kept as a State and read only in MetricsDisplay (through the lambda below): a tick makes no new screen state,
    // and nothing above MetricsDisplay reads it.
    val displayedElapsedMillis: State<Long> = viewModel.displayedElapsedMillis.collectAsStateWithLifecycle()
    // Kept as a State too, and read only by the map's camera.
    val compassHeading: State<Double?> = viewModel.compassHeading.collectAsStateWithLifecycle(initialValue = null)
    val snackBarHostState = remember { SnackbarHostState() }
    val context = LocalContext.current
    val currentOnNavigateBack by rememberUpdatedState(onNavigateBack)
    val lifecycleOwner = LocalLifecycleOwner.current

    val activity = LocalActivity.current
    // View-local, kept through a recreation: what the user answered on this screen, never the permission itself.
    var isLocationRefused by rememberSaveable { mutableStateOf(false) }
    var showLocationRefusedForGood by rememberSaveable { mutableStateOf(false) }

    val locationPermission = rememberLocationPermissionRequest(
        onGranted = { viewModel.onAction(TrackingAction.LocationPermissionGranted(initialStartPoint)) },
        onRefused = {
            isLocationRefused = true
            showLocationRefusedForGood = isLocationRefusedForGood(activity)
        }
    )
    val requestLocationAndStart: () -> Unit = remember(locationPermission, viewModel) {
        {
            locationPermission.request()
            viewModel.onAction(TrackingAction.LocationRequested)
        }
    }

    if (showLocationRefusedForGood) {
        LocationRefusedForGoodDialog(
            onOpenSettings = {
                showLocationRefusedForGood = false
                locationPermission.openAppSettings()
            },
            onDismiss = { showLocationRefusedForGood = false }
        )
    }

    // The system shows one permission request at a time, and location comes first: a session means that its question
    // was answered, or that none was needed.
    AskForNotifications(
        isDue = state.trackingState !is TrackingState.Idle || (isLocationRefused && !showLocationRefusedForGood),
        snackBarHostState = snackBarHostState
    )

    // Only from a visible screen: Android refuses to start the foreground service from the background.
    LaunchedEffect(state.isStartDue) {
        if (state.isStartDue) lifecycleOwner.lifecycle.withStarted { requestLocationAndStart() }
    }

    // Resumed, not only started: a screen that is already on its way out is not resumed again, so it does not go back a
    // second time, past the screen under it.
    LaunchedEffect(state.isSessionGone) {
        if (state.isSessionGone) lifecycleOwner.lifecycle.withResumed { currentOnNavigateBack() }
    }

    // Lint flags Context.getString on LocalContext.current because a value read in composition goes stale when the
    // Configuration changes. Here it is read once per event, when the snackbar is shown, and not kept in state.
    // Events are collected only while the screen is visible (STARTED): a snackbar that would run out with the app in
    // the background is cancelled when it stops, so the unsaved-session warning never counts as shown unseen; it is
    // still raised, and the next collection, when the screen is visible again, shows it again. Events of the Channel
    // wait for that collection.
    @Suppress("LocalContextGetResourceValueCall")
    LaunchedEffect(lifecycleOwner) {
        lifecycleOwner.repeatOnLifecycle(Lifecycle.State.STARTED) {
            viewModel.events.collect { event ->
                when (event) {
                    is TrackingEvent.ShowError -> {
                        // A child of this effect, so the next event is not held until the snackbar is
                        // dismissed; SnackbarHostState still shows queued messages one at a time, in order.
                        launch { snackBarHostState.showSnackbar(context.getString(event.error.stringRes)) }
                    }

                    is TrackingEvent.ShowSessionNotSaved -> {
                        launch {
                            snackBarHostState.showSnackbar(
                                message = context.getString(R.string.msg_session_not_saved),
                                duration = SnackbarDuration.Long
                            )
                            // Only once it ran its course on screen: a snackbar still queued, or cut off because the
                            // Root left composition or the app went to the background, leaves the warning raised.
                            viewModel.onAction(TrackingAction.SessionNotSavedShown)
                        }
                    }

                    is TrackingEvent.RequestLocationPermission -> locationPermission.request()

                    is TrackingEvent.Saved -> currentOnNavigateBack()

                    is TrackingEvent.Discarded -> currentOnNavigateBack()
                }
            }
        }
    }

    val platformActions = remember(requestLocationAndStart, context, snapshotDispatcher) {
        TrackingPlatformActions(
            requestLocationAndStart = requestLocationAndStart,
            saveSnapshot = { bitmap -> saveSnapshotToFile(context, bitmap, snapshotDispatcher) },
            navigateBack = { currentOnNavigateBack() }
        )
    }

    TrackingScreen(
        state = state,
        liveValues = TrackingLiveValues(
            elapsedMillis = { state.shownElapsedMillis(displayedElapsedMillis.value) },
            compassHeading = { compassHeading.value }
        ),
        onAction = viewModel::onAction,
        initialStartPoint = initialStartPoint,
        snackBarHostState = snackBarHostState,
        platformActions = platformActions
    )
}

/**
 * What changes between two states of the screen, every second or many times in one. Read each value only where it is
 * shown: whatever reads it is composed again at each change.
 */
class TrackingLiveValues(
    val elapsedMillis: () -> Long,
    /** Degrees clockwise from true north of the way the phone points, null while it is unknown or not needed. */
    val compassHeading: () -> Double?
)

/**
 * What the stateless screen asks the platform for (a permission, a snapshot file, the way back); [TrackingRoot]
 * provides them.
 */
class TrackingPlatformActions(
    /** Start: asks for location as needed (the disclosure first) and starts the session once it is granted. */
    val requestLocationAndStart: () -> Unit,
    val saveSnapshot: suspend (Bitmap) -> String?,
    val navigateBack: () -> Unit
)

/** What the buttons of [SessionControls] and [FinishCard] do. */
internal class TrackingBottomActions(
    /** Pause, Resume and Stop. */
    val onAction: (TrackingAction) -> Unit,
    val onStart: () -> Unit,
    /** Asks first: the recording is deleted. */
    val onDiscard: () -> Unit,
    val onFinish: () -> Unit
)

@Composable
fun TrackingScreen(
    state: TrackingScreenState,
    liveValues: TrackingLiveValues,
    onAction: (TrackingAction) -> Unit,
    initialStartPoint: Coordinates,
    snackBarHostState: SnackbarHostState,
    platformActions: TrackingPlatformActions
) {
    val hasActiveSession = state.canStop

    BackHandler(enabled = hasActiveSession) { onAction(TrackingAction.Stop) }

    val onBackRequested: () -> Unit = {
        if (hasActiveSession) onAction(TrackingAction.Stop) else platformActions.navigateBack()
    }

    // Set from a tap on Finish or Save until the snapshot path (or null) is delivered, so a repeated tap doesn't
    // write a second file. Leaving the composition cancels the save: its file is deleted, no Finish is sent.
    var isSnapshotPending by remember { mutableStateOf(false) }
    val snapshotScope = rememberCoroutineScope()
    var googleMapRef by remember { mutableStateOf<GoogleMap?>(null) }
    var mapSize by remember { mutableStateOf(IntSize.Zero) }
    val density = LocalDensity.current
    val direction = LocalLayoutDirection.current
    val systemBars = WindowInsets.systemBars.asPaddingValues()
    val besideBars = PaddingValues(
        start = systemBars.calculateStartPadding(direction),
        end = systemBars.calculateEndPadding(direction)
    )
    val topMargin = systemBars.calculateTopPadding() + TrailSpacing.space1
    // Measured from the screen's edge, but never under a navigation bar that is higher than the margin.
    val bottomMargin = maxOf(TrailSpacing.space5, systemBars.calculateBottomPadding())
    var topAreaHeight by remember { mutableIntStateOf(0) }
    var bottomAreaSize by remember { mutableStateOf(IntSize.Zero) }
    val coveredInPortrait = PaddingValues(
        start = besideBars.calculateStartPadding(direction) + TrailSpacing.space3,
        top = topMargin + with(density) { topAreaHeight.toDp() },
        end = besideBars.calculateEndPadding(direction) + TrailSpacing.space3,
        bottom = bottomMargin + with(density) { bottomAreaSize.height.toDp() } + TrailSpacing.space2
    )
    val isLandscape = LocalConfiguration.current.orientation == Configuration.ORIENTATION_LANDSCAPE
    HideStatusBarInLandscape()
    var cutouts by remember { mutableStateOf(emptyList<IntRect>()) }
    val edges = landscapeEdges(cutouts)
    var landscapeCover by remember { mutableStateOf(LandscapeCover(0, 0, 0, 0, 0)) }

    val camera = rememberTrackingCamera(initialStartPoint, state.mapViewMode)
    val mapSizeInDp = with(density) { DpSize(mapSize.width.toDp(), mapSize.height.toDp()) }
    val mapLayout = if (isLandscape) {
        landscapeCover.toMapLayout(mapSizeInDp, density)
    } else {
        TrackingMapLayout(padding = coveredInPortrait, size = mapSizeInDp)
    }
    val isSaving = isSnapshotPending || state.isSaveStarted
    TrackingCameraEffects(
        camera = camera,
        isMapReady = googleMapRef != null,
        request = TrackingCameraRequest(
            mode = state.mapViewMode,
            isModeRead = state.knownMapViewMode != null,
            pathDirection = state.drawnPath.pathDirection,
            travelDirection = state.drawnPath.travelDirection,
            location = state.followedPlace ?: initialStartPoint,
            isRecording = state.trackingState is TrackingState.Tracking,
            isFollowing = camera.isFollowing,
            isSaving = isSaving,
            layout = mapLayout
        ),
        path = state.currentPath,
        compassHeading = liveValues.compassHeading
    )
    val tilt = animateFloatAsState(
        targetValue = if (camera.isTilted) 1f else 0f,
        animationSpec = if (camera.isMoveAnimated) tween(TILT_PADDING_MILLIS) else snap(),
        label = "tracking_map_tilt"
    )
    // Read only by the map, and at the tap on Save: the animation of the tilt does not recompose this screen.
    val mapPadding: () -> PaddingValues = { camera.picturePadding ?: mapLayout.paddingAt(tilt.value, direction) }

    // Finish on the completed card and Save on the stop sheet.
    val onSave: () -> Unit = {
        val map = googleMapRef
        val retainedPath = state.retainedSnapshotPath
        if (retainedPath != null) {
            // A failed save kept its file; the retry reuses it.
            onAction(TrackingAction.Finish(retainedPath))
        } else if (map == null) {
            onAction(TrackingAction.Finish(null))
        } else if (!isSnapshotPending) {
            isSnapshotPending = true
            val paddingAtTap = mapPadding()
            camera.holdForPicture(paddingAtTap)
            snapshotScope.launch {
                try {
                    // The picture has the flat arrow in both views, and the sizes of no zoom: they are put there first.
                    awaitMarkers()
                    val filePath = map.finishSnapshot(
                        path = state.currentPath,
                        box = finishSnapshotBox(mapSize, density),
                        padding = MapPadding.of(paddingAtTap, density, direction),
                        density = density
                    )?.let { platformActions.saveSnapshot(it) }
                    // Before the flag is cleared, so the camera does not go back between the picture and the save.
                    onAction(TrackingAction.Finish(filePath))
                } finally {
                    isSnapshotPending = false
                }
            }
        }
    }

    // The session must not change while its picture is taken; the ViewModel, which refuses the same once it saves,
    // knows of the save only when the picture is there. Read at the tap: a second tap can come before the buttons
    // are drawn disabled.
    val onSessionAnswer: (TrackingAction) -> Unit = { if (!isSnapshotPending) onAction(it) }

    // Saveable, so the question is still there after a rotation, as the sheet under it is.
    var showDiscardConfirmation by rememberSaveable { mutableStateOf(false) }

    if (state.isStopSheetShown) {
        StopSheet(
            state = state,
            isSaving = isSnapshotPending || state.isSaveStarted,
            maxWidth = if (isLandscape) landscapeSheetWidth(edges, mapSize, density) else null,
            onSave = onSave,
            onDiscard = { showDiscardConfirmation = true },
            onAction = onSessionAnswer
        )
    }

    val hasSessionToDiscard = state.canDiscard || state.isStopSheetShown
    // A confirmation the session's end closed (a save, a discard elsewhere) is not opened again by the next one.
    LaunchedEffect(hasSessionToDiscard) {
        if (!hasSessionToDiscard) showDiscardConfirmation = false
    }

    // Only while there is a session to discard: a dialog left open over a saved or discarded one does nothing. After
    // the sheet, so its window is above the sheet's.
    if (showDiscardConfirmation && hasSessionToDiscard) {
        DiscardDialog(
            onConfirm = {
                showDiscardConfirmation = false
                onSessionAnswer(TrackingAction.Discard)
            },
            onDismiss = { showDiscardConfirmation = false }
        )
    }

    // The flag goes with this node, so the screen may turn off again as soon as Tracking is left.
    Surface(modifier = Modifier.fillMaxSize().keepScreenOn(), color = MaterialTheme.colorScheme.background) {
        Box(modifier = Modifier.fillMaxSize()) {
            TrackingMap(
                state = state,
                camera = camera,
                isSaving = isSaving,
                contentPadding = mapPadding,
                onSizeChanged = { mapSize = it },
                onMapReady = {
                    googleMapRef = it
                    camera.shownMap.map = it
                }
            )
            SystemGestureStrips(Modifier.fillMaxSize())

            val topActions = TrackingTopActions(
                onBack = onBackRequested,
                onSwitchMapView = { onAction(TrackingAction.SwitchMapView) }.takeIf { !isSaving }
            )
            val bottomActions = TrackingBottomActions(
                onAction = onAction,
                onStart = platformActions.requestLocationAndStart,
                onDiscard = { showDiscardConfirmation = true },
                onFinish = onSave
            )
            val zoomButtons: @Composable () -> Unit = {
                if (state.notStartedReason == null) {
                    ZoomButtons(isEnabled = !isSaving, onZoomBy = camera::zoomBy)
                }
            }
            // Discard and its save flag are in the target, so the card that fades out keeps its own buttons
            // (canSave and canDiscard change together: both are Finished only). The key leaves out the save flag:
            // its change at a Finish updates the card without animating it again.
            val bottomArea: @Composable (Modifier) -> Unit = { modifier ->
                AnimatedContent(
                    targetState = Triple(state.canSave, state.canDiscard, state.isSaveStarted),
                    modifier = modifier.fillMaxWidth(),
                    contentKey = { (completed, discardable, _) -> completed to discardable },
                    transitionSpec = {
                        (fadeIn() + slideInVertically { fullHeight -> fullHeight / 2 }) togetherWith fadeOut() using
                            // The shadows reach outside of the content.
                            SizeTransform(clip = false)
                    },
                    contentAlignment = Alignment.BottomCenter,
                    label = "tracking_controls"
                ) { (completed, discardable, saveStarted) ->
                    val placed =
                        if (isLandscape) Modifier.landscapeBottomArea(edges, isFinishCard = completed) else Modifier
                    // The size of what is shown, at once and not during the animation. What fades out can still change:
                    // the controls of a session that finished have no button left.
                    val isLeaving = completed != state.canSave
                    val measured = placed.onSizeChanged { if (!isLeaving) bottomAreaSize = it }
                    if (completed) {
                        FinishCard(
                            onFinish = bottomActions.onFinish,
                            onDiscard = bottomActions.onDiscard.takeIf { discardable },
                            // Not while a Finish waits for its snapshot or saves the session.
                            isDiscardEnabled = !isSnapshotPending && !saveStarted,
                            modifier = measured
                        )
                    } else {
                        SessionControls(
                            state = state,
                            actions = bottomActions,
                            modifier = measured,
                            isStackNarrow = isLandscape
                        )
                    }
                }
            }

            if (isLandscape) {
                TrackingLandscapeLayout(
                    overlays = LandscapeOverlays(
                        card = {
                            state.currentMetrics?.let { metrics ->
                                MetricsDisplay(
                                    metrics = metrics,
                                    elapsedMillis = liveValues.elapsedMillis,
                                    speed = state.shownSpeed,
                                    calories = state.shownCalories,
                                    contentModifier = Modifier.verticalScroll(rememberScrollState())
                                )
                            }
                        },
                        back = { BackButton(topActions) },
                        mapView = { MapViewButton(state, topActions) },
                        chip = { StateChip(state) },
                        messages = { LandscapeMessages(state.notStartedReason, snackBarHostState) },
                        camera = LandscapeCameraButtons(
                            zoom = zoomButtons,
                            recenter = { if (!camera.isFollowing) RecenterButton(onClick = camera::recenter) }
                        )
                    ),
                    edges = edges,
                    bottomArea = LandscapeBottomArea(
                        size = bottomAreaSize,
                        isFinishCard = state.canSave,
                        content = { bottomArea(Modifier) }
                    ),
                    onCoverChanged = { landscapeCover = it },
                    modifier = Modifier.fillMaxSize().onCutoutsChanged { cutouts = it }
                )
            } else {
                TrackingTopArea(
                    state = state,
                    elapsedMillis = liveValues.elapsedMillis,
                    snackBarHostState = snackBarHostState,
                    actions = topActions,
                    onHeightChanged = { topAreaHeight = it },
                    modifier = Modifier
                        .align(Alignment.TopCenter)
                        .padding(besideBars)
                        .padding(top = topMargin)
                )

                // On the line of the Google logo, which is at the left.
                Row(
                    modifier = Modifier
                        .align(Alignment.BottomEnd)
                        .padding(besideBars)
                        .padding(end = TrailSpacing.space3, bottom = coveredInPortrait.calculateBottomPadding()),
                    horizontalArrangement = Arrangement.spacedBy(TrailSpacing.space2),
                    verticalAlignment = Alignment.Bottom
                ) {
                    if (!camera.isFollowing) RecenterButton(onClick = camera::recenter)
                    zoomButtons()
                }

                bottomArea(
                    Modifier
                        .align(Alignment.BottomCenter)
                        .padding(besideBars)
                        .padding(horizontal = TrailSpacing.space3)
                        .padding(bottom = bottomMargin)
                )
            }
        }
    }
}

/** Two frames: in the first the markers are composed again, and in the second they are on the map. */
private suspend fun awaitMarkers() = repeat(2) { withFrameNanos { } }

/** The map and what is drawn on it. [contentPadding] is read here only, as it moves with the camera's tilt. */
@Composable
private fun TrackingMap(
    state: TrackingScreenState,
    camera: TrackingCamera,
    isSaving: Boolean,
    contentPadding: () -> PaddingValues,
    onSizeChanged: (IntSize) -> Unit,
    onMapReady: (GoogleMap) -> Unit
) {
    val padding = contentPadding()
    // The picture is flat and the same in both views.
    val isSolid = state.mapViewMode == MapViewMode.ThreeD && !isSaving
    // The picture's lines are as wide as on every other map, whatever its zoom, and its arrow goes with them.
    val sizeFactor = remember(camera, isSaving) { { if (isSaving) 1f else camera.sizeFactor } }
    TrailGoogleMap(
        cameraPositionState = camera.positionState,
        modifier = Modifier.onSizeChanged(onSizeChanged),
        controls = TrailMapControls(
            contentPadding = padding,
            zoomControlsEnabled = false,
            compassEnabled = false,
            // Nobody moves the map away under the picture.
            gesturesEnabled = !isSaving,
            // While following, a pinch zooms around the location instead of moving it away.
            panWhileZoomingEnabled = !camera.isFollowing,
            buildingsEnabled = isSolid
        )
    ) {
        // In the map's own composition, so it runs when the map was given this padding.
        SideEffect { camera.shownMap.padding = padding }

        if (state.plannedRoutePoints.isNotEmpty()) {
            RoutePolyline(
                points = state.plannedRoutePoints,
                color = MaterialTheme.colorScheme.outline,
                widthFactor = sizeFactor
            )
        }

        if (state.traveledSegmentToDraw.isNotEmpty()) {
            RoutePolyline(
                points = state.traveledSegmentToDraw,
                color = MaterialTheme.colorScheme.primary,
                widthFactor = sizeFactor
            )
        }

        // Last, so the recorded lines are on top of the planned route.
        RoutePolylines(lines = state.drawnPath.lines, widthFactor = sizeFactor)

        state.drawnPath.location?.let { location ->
            ShownLocationMarker(
                camera = camera,
                last = ShownLocation(location, state.drawnPath.pathDirection ?: 0.0),
                sizeFactor = sizeFactor,
                isSolid = isSolid,
                isInPicture = isSaving
            )
        }

        // MapEffect is the only maps-compose hook that exposes the raw GoogleMap,
        // which the Finish button needs for its picture (finishSnapshot).
        @OptIn(MapsComposeExperimentalApi::class)
        MapEffect(Unit) { map ->
            onMapReady(map)
        }
    }
}

/**
 * On its own, as the shown location changes in every frame of a move. [last], which points along the path, is shown
 * until there is one, and its direction is the picture's in both views.
 */
@Composable
private fun ShownLocationMarker(
    camera: TrackingCamera,
    last: ShownLocation,
    sizeFactor: () -> Float,
    isSolid: Boolean,
    isInPicture: Boolean
) {
    val shown = camera.shownLocation ?: last
    CurrentLocationMarker(
        coordinates = shown.coordinates,
        direction = if (isInPicture) last.direction else shown.direction,
        sizeFactor = sizeFactor(),
        mapBearing = if (isSolid) camera.mapBearing else null
    )
}

/** Hands [camera] each new [request], each turn of the phone and each change of the map's camera. */
@Composable
private fun TrackingCameraEffects(
    camera: TrackingCamera,
    isMapReady: Boolean,
    request: TrackingCameraRequest,
    path: List<Coordinates>,
    compassHeading: () -> Double?
) {
    val currentCompassHeading by rememberUpdatedState(compassHeading)
    val hasPath = path.isNotEmpty()
    SideEffect { if (!hasPath) camera.onNoPath() }

    // CameraUpdateFactory throws until the Maps SDK is initialized, which a map existing proves, so the camera is moved
    // only then. The path is a key by its presence alone: the request has its last point.
    LaunchedEffect(camera, isMapReady, request, hasPath) {
        if (isMapReady) camera.update(request, path)
    }

    // Not part of the request: a turn of the phone composes nothing but the marker again.
    LaunchedEffect(camera) {
        snapshotFlow { currentCompassHeading() }.collect { camera.compassHeading = it }
    }

    LaunchedEffect(camera) {
        val position = camera.positionState
        snapshotFlow { Triple(position.isMoving, position.cameraMoveStartedReason, position.position) }
            .collect { camera.onCameraChanged() }
    }

    LifecycleStartEffect(camera) {
        camera.endCutOffGesture()
        onStopOrDispose { camera.endCutOffGesture() }
    }
}

@Composable
private fun DiscardDialog(onConfirm: () -> Unit, onDismiss: () -> Unit) {
    AlertDialog(
        onDismissRequest = onDismiss,
        title = {
            HideStatusBarInLandscape()
            Text(stringResource(R.string.dialog_discard_title))
        },
        // On a low screen large text leaves less height than the message needs.
        text = {
            Text(stringResource(R.string.dialog_discard_message), Modifier.verticalScroll(rememberScrollState()))
        },
        confirmButton = {
            TextButton(
                onClick = onConfirm,
                colors = ButtonDefaults.textButtonColors(contentColor = MaterialTheme.colorScheme.error)
            ) {
                Text(stringResource(R.string.dialog_discard_confirm))
            }
        },
        dismissButton = {
            TextButton(onClick = onDismiss) {
                Text(stringResource(R.string.dialog_discard_dismiss))
            }
        },
        properties = trackingDialogProperties()
    )
}

// Detekt counts private @Preview functions as unused; they are only used by the IDE preview.
@Suppress("UnusedPrivateMember")
@Preview(showBackground = true)
@Preview(showBackground = true, device = "spec:width=411dp,height=891dp,orientation=landscape")
@Composable
private fun TrackingScreenPreview() {
    val plannedRoute = listOf(
        Coordinates(latitude = 52.520, longitude = 13.405),
        Coordinates(latitude = 52.523, longitude = 13.401),
        Coordinates(latitude = 52.525, longitude = 13.410),
        Coordinates(latitude = 52.520, longitude = 13.405)
    )
    val path = plannedRoute.take(2)
    val metrics = TrackingMetrics(
        elapsedMillis = 754_000L,
        lastUpdateElapsedRealtimeMillis = 754_000L,
        distanceMeters = 2_140.0,
        path = path,
        currentSpeedMetersPerSecond = 2.8f
    )
    TrailMetricsTheme {
        TrackingScreen(
            state = TrackingScreenState(
                trackingState = TrackingState.Tracking(metrics),
                drawnPath = DrawnPath.of(plannedRoute).after(metrics),
                calories = 148.0,
                plannedRoutePoints = plannedRoute,
                routeProgress = RouteProgress(
                    traveledSegment = path,
                    remainingSegment = plannedRoute.drop(1),
                    lastIndex = 1
                )
            ),
            liveValues = TrackingLiveValues(elapsedMillis = { 754_000L }, compassHeading = { null }),
            onAction = {},
            initialStartPoint = plannedRoute.first(),
            snackBarHostState = remember { SnackbarHostState() },
            platformActions = TrackingPlatformActions(
                requestLocationAndStart = {},
                saveSnapshot = { null },
                navigateBack = {}
            )
        )
    }
}

internal typealias CoreStrings = dev.roozbahani.trailmetrics.core.ui.R.string

private const val TILT_PADDING_MILLIS = 300

/**
 * Asks for the notification permission (API 33+) once [isDue], only when it is not granted at that moment. A refusal is
 * explained by a snackbar whose action opens the app's notification settings: without the permission, the
 * recording's notification and its Stop button are not shown.
 */
@Composable
private fun AskForNotifications(isDue: Boolean, snackBarHostState: SnackbarHostState) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val deniedMessage = stringResource(R.string.msg_notifications_denied)
    val settingsLabel = stringResource(R.string.btn_notification_settings)
    // Asked once per entry, not again after a recreation (a rotation): view-local UI state, not the permission state.
    var isAsked by rememberSaveable { mutableStateOf(false) }

    val launcher = rememberLauncherForActivityResult(
        contract = ActivityResultContracts.RequestPermission()
    ) { isGranted ->
        if (!isGranted) {
            scope.launch {
                val result = snackBarHostState.showSnackbar(
                    message = deniedMessage,
                    actionLabel = settingsLabel,
                    duration = SnackbarDuration.Long
                )
                if (result == SnackbarResult.ActionPerformed) {
                    context.startActivity(
                        Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
                            .putExtra(Settings.EXTRA_APP_PACKAGE, context.packageName)
                    )
                }
            }
        }
    }

    LaunchedEffect(isDue) {
        if (!isDue || isAsked) return@LaunchedEffect
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
            ContextCompat.checkSelfPermission(context, Manifest.permission.POST_NOTIFICATIONS) !=
            PackageManager.PERMISSION_GRANTED
        ) {
            isAsked = true
            launcher.launch(Manifest.permission.POST_NOTIFICATIONS)
        }
    }
}
