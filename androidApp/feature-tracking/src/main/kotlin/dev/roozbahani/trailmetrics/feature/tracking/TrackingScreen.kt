package dev.roozbahani.trailmetrics.feature.tracking

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.os.Build
import android.provider.Settings
import androidx.activity.compose.BackHandler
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

    val locationPermission = rememberLocationPermissionRequest(
        onGranted = { viewModel.onAction(TrackingAction.LocationPermissionGranted(initialStartPoint)) }
    )

    AskForNotificationsOnEntry(snackBarHostState)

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

    val platformActions = remember(locationPermission, context, snapshotDispatcher) {
        TrackingPlatformActions(
            requestLocationAndStart = { locationPermission.request() },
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

    var showExitConfirmation by remember { mutableStateOf(false) }
    val hasActiveSession = state.canStop

    BackHandler(enabled = hasActiveSession) {
        showExitConfirmation = true
    }

    val onBackRequested: () -> Unit = {
        if (hasActiveSession) {
            showExitConfirmation = true
        } else {
            platformActions.navigateBack()
        }
    }

    if (showExitConfirmation) {
        AlertDialog(
            onDismissRequest = { showExitConfirmation = false },
            title = { Text(stringResource(R.string.dialog_exit_tracking_title)) },
            text = { Text(stringResource(R.string.dialog_exit_tracking_message)) },
            confirmButton = {
                TextButton(onClick = {
                    showExitConfirmation = false
                    onAction(TrackingAction.Stop)
                    platformActions.navigateBack()
                }) {
                    Text(stringResource(R.string.dialog_exit_tracking_confirm))
                }
            },
            dismissButton = {
                TextButton(onClick = { showExitConfirmation = false }) {
                    Text(stringResource(R.string.dialog_exit_tracking_dismiss))
                }
            }
        )
    }

    var showDiscardConfirmation by remember { mutableStateOf(false) }
    // A confirmation the session's end closed (a save, a discard elsewhere) is not opened again by the next finish.
    LaunchedEffect(state.canDiscard) {
        if (!state.canDiscard) showDiscardConfirmation = false
    }

    // Only while a finished session can be discarded: a dialog left open over a saved or discarded one does nothing.
    if (showDiscardConfirmation && state.canDiscard) {
        AlertDialog(
            onDismissRequest = { showDiscardConfirmation = false },
            title = { Text(stringResource(R.string.dialog_discard_finished_title)) },
            text = { Text(stringResource(R.string.dialog_discard_finished_message)) },
            confirmButton = {
                TextButton(
                    onClick = {
                        showDiscardConfirmation = false
                        onAction(TrackingAction.DiscardFinished)
                    },
                    colors = ButtonDefaults.textButtonColors(contentColor = MaterialTheme.colorScheme.error)
                ) {
                    Text(stringResource(R.string.dialog_discard_finished_confirm))
                }
            },
            dismissButton = {
                TextButton(onClick = { showDiscardConfirmation = false }) {
                    Text(stringResource(R.string.dialog_discard_finished_dismiss))
                }
            }
        )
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

    // Set from a Finish tap until the snapshot path (or null) is delivered, so a repeated tap doesn't
    // write a second file. Leaving the composition cancels the save: its file is deleted, no Finish is sent.
    var isSnapshotPending by remember { mutableStateOf(false) }
    val snapshotScope = rememberCoroutineScope()
    var mapSize by remember { mutableStateOf(IntSize.Zero) }
    val density = LocalDensity.current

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
                        calories = state.calories
                    )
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
                                        onClick = {
                                            val map = googleMapRef
                                            val retainedPath = state.retainedSnapshotPath
                                            if (retainedPath != null) {
                                                // A failed save kept its file; the retry reuses it.
                                                onAction(TrackingAction.Finish(retainedPath))
                                            } else if (map != null) {
                                                if (!isSnapshotPending) {
                                                    isSnapshotPending = true
                                                    snapshotScope.launch {
                                                        val filePath = try {
                                                            val box = finishSnapshotBox(mapSize, density)
                                                            map.finishSnapshot(state.currentPath, box)
                                                                ?.let { platformActions.saveSnapshot(it) }
                                                        } finally {
                                                            isSnapshotPending = false
                                                        }
                                                        onAction(TrackingAction.Finish(filePath))
                                                    }
                                                }
                                            } else {
                                                onAction(TrackingAction.Finish(null))
                                            }
                                        }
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
                                Button( // Stop: asks first, with the same dialog as Back
                                    onClick = { showExitConfirmation = true },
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

            ErrorSnackbarHost(
                hostState = snackBarHostState,
                modifier = Modifier.align(Alignment.TopCenter)
            )
        }
    }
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

private typealias CoreStrings = dev.roozbahani.trailmetrics.core.ui.R.string

private const val DEFAULT_ZOOM = 15f

// Keeps the fitted path off the screen edge; well under half of any phone's width.
private const val FIT_PADDING_PX = 120

/**
 * Asks for the notification permission (API 33+) on entry, only when it is not granted at that moment. A refusal is
 * explained by a snackbar whose action opens the app's notification settings: without the permission, the
 * recording's notification and its Stop button are not shown.
 */
@Composable
private fun AskForNotificationsOnEntry(snackBarHostState: SnackbarHostState) {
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

    LaunchedEffect(Unit) {
        if (!isAsked && Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
            ContextCompat.checkSelfPermission(context, Manifest.permission.POST_NOTIFICATIONS) !=
            PackageManager.PERMISSION_GRANTED
        ) {
            isAsked = true
            launcher.launch(Manifest.permission.POST_NOTIFICATIONS)
        }
    }
}
