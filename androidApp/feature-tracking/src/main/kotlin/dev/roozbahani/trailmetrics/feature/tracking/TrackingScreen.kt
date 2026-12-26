package dev.roozbahani.trailmetrics.feature.tracking

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.os.Build
import android.provider.Settings
import androidx.activity.compose.BackHandler
import androidx.activity.compose.LocalActivity
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInVertically
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.filled.Check
import androidx.compose.material.icons.filled.Delete
import androidx.compose.material.icons.filled.LocalFireDepartment
import androidx.compose.material.icons.filled.Pause
import androidx.compose.material.icons.filled.PlayArrow
import androidx.compose.material.icons.filled.Route
import androidx.compose.material.icons.filled.Speed
import androidx.compose.material.icons.filled.Stop
import androidx.compose.material.icons.filled.Timer
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.FilledIconButton
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButtonDefaults
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Scaffold
import androidx.compose.material3.SnackbarDuration
import androidx.compose.material3.SnackbarHost
import androidx.compose.material3.SnackbarHostState
import androidx.compose.material3.SnackbarResult
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.State
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.tooling.preview.Preview
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.dp
import androidx.core.content.ContextCompat
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.repeatOnLifecycle
import androidx.lifecycle.withResumed
import androidx.lifecycle.withStarted
import com.google.android.gms.maps.CameraUpdateFactory
import com.google.android.gms.maps.GoogleMap
import com.google.android.gms.maps.model.CameraPosition
import com.google.android.gms.maps.model.LatLng
import com.google.android.gms.maps.model.LatLngBounds
import com.google.maps.android.compose.MapEffect
import com.google.maps.android.compose.MapsComposeExperimentalApi
import com.google.maps.android.compose.rememberCameraPositionState
import dev.roozbahani.trailmetrics.core.designsystem.component.ErrorSnackbarHost
import dev.roozbahani.trailmetrics.core.designsystem.component.MetricCell
import dev.roozbahani.trailmetrics.core.designsystem.theme.TrailMetricsTheme
import dev.roozbahani.trailmetrics.core.designsystem.theme.TrailSpacing
import dev.roozbahani.trailmetrics.core.designsystem.theme.trailColors
import dev.roozbahani.trailmetrics.core.error.stringRes
import dev.roozbahani.trailmetrics.core.map.CurrentLocationMarker
import dev.roozbahani.trailmetrics.core.map.RoutePolyline
import dev.roozbahani.trailmetrics.core.map.TrailGoogleMap
import dev.roozbahani.trailmetrics.core.ui.format.rememberMetricTexts
import dev.roozbahani.trailmetrics.core.ui.permission.rememberLocationPermissionRequest
import dev.roozbahani.trailmetrics.domain.model.ActivityType
import dev.roozbahani.trailmetrics.domain.model.Coordinates
import dev.roozbahani.trailmetrics.domain.model.RouteProgress
import dev.roozbahani.trailmetrics.domain.model.TrackingMetrics
import dev.roozbahani.trailmetrics.domain.model.TrackingState
import dev.roozbahani.trailmetrics.domain.model.pathLines
import dev.roozbahani.trailmetrics.domain.usecase.ShownSpeed
import dev.roozbahani.trailmetrics.domain.usecase.SpeedKind
import dev.roozbahani.trailmetrics.feature.tracking.di.snapshotDispatcherQualifier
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
            plannedRoutePoints
        )
    })
    val state: TrackingScreenState by viewModel.state.collectAsStateWithLifecycle()
    // Kept as a State and read only in MetricsDisplay (through the lambda below): a tick makes no new screen state,
    // and nothing above MetricsDisplay reads it.
    val displayedElapsedMillis: State<Long> = viewModel.displayedElapsedMillis.collectAsStateWithLifecycle()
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

    // Resumed, not only started: the notification's Stop has the app go back to Route as well, and a screen that is
    // already on its way out is not resumed again, so it does not go back a second time, past Route.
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
        elapsedMillis = { state.shownElapsedMillis(displayedElapsedMillis.value) },
        onAction = viewModel::onAction,
        initialStartPoint = initialStartPoint,
        snackBarHostState = snackBarHostState,
        platformActions = platformActions
    )
}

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

@Composable
fun TrackingScreen(
    state: TrackingScreenState,
    elapsedMillis: () -> Long,
    onAction: (TrackingAction) -> Unit,
    initialStartPoint: Coordinates,
    snackBarHostState: SnackbarHostState,
    platformActions: TrackingPlatformActions
) {
    val cameraPositionState = rememberCameraPositionState()
    val context = LocalContext.current

    val hasActiveSession = state.canStop

    BackHandler(enabled = hasActiveSession) { onAction(TrackingAction.Stop) }

    val onBackRequested: () -> Unit = {
        if (hasActiveSession) onAction(TrackingAction.Stop) else platformActions.navigateBack()
    }

    LaunchedEffect(initialStartPoint) {
        cameraPositionState.position = CameraPosition.fromLatLngZoom(
            LatLng(initialStartPoint.latitude, initialStartPoint.longitude),
            DEFAULT_ZOOM
        )
    }

    var googleMapRef by remember { mutableStateOf<GoogleMap?>(null) }

    // CameraUpdateFactory throws until the Maps SDK is initialized, which a map existing proves, so the
    // update is built only once googleMapRef is set (and again for the latest path when it is).
    // Not saveable on purpose: after process death the flag must be false again, so the restored
    // session is fitted. A recreated screen (rotation) fits a path of 2+ points once more.
    var pathAlreadySeen by remember { mutableStateOf(false) }
    val displayMetrics = context.resources.displayMetrics

    LaunchedEffect(state.currentPath, googleMapRef) {
        if (googleMapRef == null) return@LaunchedEffect
        val path = state.currentPath
        val plan = cameraPlanFor(path, pathAlreadySeen)
        if (path.isNotEmpty()) pathAlreadySeen = true
        when (plan) {
            CameraPlan.None -> Unit
            CameraPlan.FollowLastPoint -> path.last().let { coordinates ->
                cameraPositionState.animate(
                    CameraUpdateFactory.newLatLng(LatLng(coordinates.latitude, coordinates.longitude))
                )
            }
            // The screen size stands in for the map's, which may not be laid out yet (the size-less
            // newLatLngBounds overload throws then).
            CameraPlan.FitPath -> cameraPositionState.animate(
                CameraUpdateFactory.newLatLngBounds(
                    LatLngBounds.builder().apply {
                        path.forEach { include(LatLng(it.latitude, it.longitude)) }
                    }.build(),
                    displayMetrics.widthPixels,
                    displayMetrics.heightPixels,
                    FIT_PADDING_PX
                )
            )
        }
    }

    val currentLocation = state.currentPath.lastOrNull()

    // Set from a tap on Finish or Save until the snapshot path (or null) is delivered, so a repeated tap doesn't
    // write a second file. Leaving the composition cancels the save: its file is deleted, no Finish is sent.
    var isSnapshotPending by remember { mutableStateOf(false) }
    val snapshotScope = rememberCoroutineScope()
    var mapSize by remember { mutableStateOf(IntSize.Zero) }
    val density = LocalDensity.current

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
            snapshotScope.launch {
                val filePath = try {
                    map.finishSnapshot(state.currentPath, finishSnapshotBox(mapSize, density))
                        ?.let { platformActions.saveSnapshot(it) }
                } finally {
                    isSnapshotPending = false
                }
                onAction(TrackingAction.Finish(filePath))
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

    Scaffold { innerPadding ->
        Box(
            modifier = Modifier
                .fillMaxSize()
                .padding(innerPadding)
        ) {
            TrailGoogleMap(
                cameraPositionState = cameraPositionState,
                modifier = Modifier.onSizeChanged { mapSize = it }
            ) {
                if (state.plannedRoutePoints.isNotEmpty()) {
                    RoutePolyline(
                        points = state.plannedRoutePoints,
                        color = MaterialTheme.colorScheme.outline
                    )
                }

                if (state.traveledSegmentToDraw.isNotEmpty()) {
                    RoutePolyline(points = state.traveledSegmentToDraw, color = MaterialTheme.colorScheme.primary)
                }

                // Last, so the recorded lines are on top of the planned route. One polyline per line, keyed by its
                // index: a line that is the same instance as before is skipped, so a fix redraws only the last line.
                state.recordedLines.forEachIndexed { index, line ->
                    key(index) {
                        RoutePolyline(points = line.points, color = MaterialTheme.colorScheme.primary)
                    }
                }

                CurrentLocationMarker(coordinates = currentLocation ?: initialStartPoint)

                // MapEffect is the only maps-compose hook that exposes the raw GoogleMap,
                // which the Finish button needs for its picture (finishSnapshot).
                @OptIn(MapsComposeExperimentalApi::class)
                MapEffect(Unit) { map ->
                    googleMapRef = map
                }
            }

            FilledIconButton(
                onClick = onBackRequested,
                colors = IconButtonDefaults.filledIconButtonColors(
                    containerColor = MaterialTheme.colorScheme.surface
                ),
                modifier = Modifier
                    .align(Alignment.TopStart)
                    .padding(16.dp)
                    .shadow(elevation = 4.dp, shape = CircleShape)
            ) {
                Icon(
                    imageVector = Icons.AutoMirrored.Filled.ArrowBack,
                    contentDescription = stringResource(R.string.cd_navigate_back)
                )
            }

            Column(
                modifier = Modifier
                    .align(Alignment.BottomCenter)
                    .fillMaxWidth()
                    .padding(16.dp),
                horizontalAlignment = Alignment.CenterHorizontally
            ) {
                state.currentMetrics?.let { metrics ->
                    MetricsDisplay(
                        metrics = metrics,
                        elapsedMillis = elapsedMillis,
                        speed = state.shownSpeed,
                        calories = state.shownCalories
                    )
                    if (state.isWaitingForFirstFix) {
                        Spacer(modifier = Modifier.height(TrailSpacing.space2))
                        FindingLocationChip()
                    }
                    Spacer(modifier = Modifier.height(16.dp))
                }

                // Discard and its save flag are in the target, so the card that fades out keeps its own buttons
                // (canSave and canDiscard change together: both are Finished only). The key leaves out the save flag:
                // its change at a Finish updates the card without animating it again.
                AnimatedContent(
                    targetState = Triple(state.canSave, state.canDiscard, state.isSaveStarted),
                    contentKey = { (completed, discardable, _) -> completed to discardable },
                    transitionSpec = {
                        (fadeIn() + slideInVertically { fullHeight -> fullHeight / 2 }) togetherWith fadeOut()
                    },
                    label = "tracking_controls"
                ) { (completed, discardable, saveStarted) ->
                    if (completed) {
                        Card(
                            colors = CardDefaults.cardColors(
                                containerColor = MaterialTheme.colorScheme.primaryContainer
                            ),
                            elevation = CardDefaults.cardElevation(defaultElevation = 4.dp)
                        ) {
                            Column(
                                modifier = Modifier.padding(24.dp),
                                horizontalAlignment = Alignment.CenterHorizontally
                            ) {
                                Text(
                                    text = stringResource(R.string.msg_route_completed),
                                    style = MaterialTheme.typography.titleMedium,
                                    color = MaterialTheme.colorScheme.onPrimaryContainer
                                )
                                Spacer(Modifier.height(12.dp))
                                Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                                    if (discardable) {
                                        OutlinedButton( // Asks first, the recording is deleted
                                            onClick = { showDiscardConfirmation = true },
                                            // Not while a Finish waits for its snapshot or saves the session.
                                            enabled = !isSnapshotPending && !saveStarted,
                                            colors = ButtonDefaults.outlinedButtonColors(
                                                contentColor = MaterialTheme.colorScheme.error
                                            )
                                        ) {
                                            Icon(imageVector = Icons.Filled.Delete, contentDescription = null)
                                            Spacer(Modifier.width(8.dp))
                                            Text(stringResource(R.string.btn_tracking_discard))
                                        }
                                    }
                                    Button(
                                        onClick = onSave
                                    ) {
                                        Icon(
                                            imageVector = Icons.Filled.Check,
                                            contentDescription = null
                                        )
                                        Spacer(Modifier.width(8.dp))
                                        Text(stringResource(R.string.btn_tracking_finish))
                                    }
                                }
                            }
                        }
                    } else {
                        Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                            if (state.canStart) {
                                Button(
                                    onClick = { platformActions.requestLocationAndStart() }
                                ) {
                                    Icon(
                                        imageVector = Icons.Filled.PlayArrow,
                                        contentDescription = null
                                    )
                                    Spacer(Modifier.width(8.dp))
                                    Text(stringResource(R.string.btn_tracking_start))
                                }
                            }
                            if (state.canPause) {
                                Button(
                                    onClick = { onAction(TrackingAction.Pause) },
                                    enabled = state.isPauseEnabled,
                                    colors = ButtonDefaults.buttonColors(
                                        containerColor = MaterialTheme.trailColors.warning,
                                        contentColor = MaterialTheme.trailColors.onWarning
                                    )
                                ) {
                                    Icon(
                                        imageVector = Icons.Filled.Pause,
                                        contentDescription = null
                                    )
                                    Spacer(Modifier.width(8.dp))
                                    Text(stringResource(R.string.btn_tracking_pause))
                                }
                            }
                            if (state.canResume) {
                                Button(
                                    onClick = { onAction(TrackingAction.Resume) }
                                ) {
                                    Icon(
                                        imageVector = Icons.Filled.PlayArrow,
                                        contentDescription = null
                                    )
                                    Spacer(Modifier.width(8.dp))
                                    Text(stringResource(R.string.btn_tracking_resume))
                                }
                            }
                            if (state.canStop) {
                                Button(
                                    onClick = { onAction(TrackingAction.Stop) },
                                    colors = ButtonDefaults.buttonColors(
                                        containerColor = MaterialTheme.colorScheme.error,
                                        contentColor = MaterialTheme.colorScheme.onError
                                    )
                                ) {
                                    Icon(imageVector = Icons.Filled.Stop, contentDescription = null)
                                    Spacer(Modifier.width(8.dp))
                                    Text(stringResource(R.string.btn_tracking_stop))
                                }
                            }
                        }
                    }
                }
            }

            val notStartedReason = state.notStartedReason
            if (notStartedReason == null) {
                ErrorSnackbarHost(
                    hostState = snackBarHostState,
                    modifier = Modifier.align(Alignment.TopCenter)
                )
            } else {
                // The message has the place of the snackbars, which come under it.
                Column(modifier = Modifier.align(Alignment.TopCenter).padding(top = NOT_STARTED_MESSAGE_TOP)) {
                    NotStartedMessage(
                        reason = notStartedReason,
                        modifier = Modifier.padding(horizontal = TrailSpacing.space3)
                    )
                    SnackbarHost(hostState = snackBarHostState)
                }
            }
        }
    }
}

@Composable
private fun DiscardDialog(onConfirm: () -> Unit, onDismiss: () -> Unit) {
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text(stringResource(R.string.dialog_discard_title)) },
        text = { Text(stringResource(R.string.dialog_discard_message)) },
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
        }
    )
}

@Composable
fun MetricsDisplay(
    metrics: TrackingMetrics,
    /** Read here only (a deferred read): a tick makes no new screen state, so it does not recompose the screen. */
    elapsedMillis: () -> Long,
    /** `domain`'s choice of speed: the last fix's while Tracking, the session's average while Paused and Finished. */
    speed: ShownSpeed?,
    calories: Double?,
    modifier: Modifier = Modifier
) {
    // Remembered here, outside the Card's content where elapsedMillis() is read: the tick each second recomposes
    // that content and reuses this instance; only a change of the composition's locale builds a new one.
    val metricTexts = rememberMetricTexts()
    Card(
        modifier = modifier,
        colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surfaceContainerHigh),
        elevation = CardDefaults.cardElevation(defaultElevation = 4.dp)
    ) {
        Column(modifier = Modifier.padding(8.dp)) {
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                MetricCell(
                    label = stringResource(CoreStrings.label_distance),
                    value = metricTexts.distance(metrics.distanceMeters),
                    icon = Icons.Filled.Route,
                    modifier = Modifier.weight(1f)
                )
                MetricCell(
                    label = stringResource(CoreStrings.label_time),
                    value = metricTexts.elapsedTime(elapsedMillis()),
                    icon = Icons.Filled.Timer,
                    modifier = Modifier.weight(1f)
                )
            }
            Spacer(Modifier.height(8.dp))
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                MetricCell(
                    label = stringResource(
                        when (speed?.kind) {
                            SpeedKind.Average -> CoreStrings.label_average_speed
                            SpeedKind.Current, null -> CoreStrings.label_speed
                        }
                    ),
                    value = metricTexts.speed(speed?.metersPerSecond),
                    icon = Icons.Filled.Speed,
                    modifier = Modifier.weight(1f)
                )
                MetricCell(
                    label = stringResource(CoreStrings.label_calories),
                    value = metricTexts.calories(calories),
                    icon = Icons.Filled.LocalFireDepartment,
                    modifier = Modifier.weight(1f)
                )
            }
        }
    }
}

// Detekt counts private @Preview functions as unused; they are only used by the IDE preview.
@Suppress("UnusedPrivateMember")
@Preview(showBackground = true)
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
                recordedLines = metrics.pathLines(previous = emptyList()),
                calories = 148.0,
                plannedRoutePoints = plannedRoute,
                routeProgress = RouteProgress(
                    traveledSegment = path,
                    remainingSegment = plannedRoute.drop(1),
                    lastIndex = 1
                )
            ),
            elapsedMillis = { 754_000L },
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

private const val DEFAULT_ZOOM = 15f

// Under the Back button, level with ErrorSnackbarHost.
private val NOT_STARTED_MESSAGE_TOP = 72.dp

// Keeps the fitted path off the screen edge; well under half of any phone's width.
private const val FIT_PADDING_PX = 120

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
