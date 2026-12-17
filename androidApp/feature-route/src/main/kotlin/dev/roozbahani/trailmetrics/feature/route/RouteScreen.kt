package dev.roozbahani.trailmetrics.feature.route

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.DirectionsBike
import androidx.compose.material.icons.automirrored.filled.DirectionsRun
import androidx.compose.material.icons.automirrored.filled.DirectionsWalk
import androidx.compose.material.icons.filled.LocationOn
import androidx.compose.material.icons.filled.Person
import androidx.compose.material.icons.filled.Refresh
import androidx.compose.material3.Button
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.FilledIconButton
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButtonDefaults
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Scaffold
import androidx.compose.material3.SegmentedButton
import androidx.compose.material3.SegmentedButtonDefaults
import androidx.compose.material3.SingleChoiceSegmentedButtonRow
import androidx.compose.material3.SnackbarDuration
import androidx.compose.material3.SnackbarHostState
import androidx.compose.material3.SnackbarResult
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.tooling.preview.Preview
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.google.android.gms.maps.CameraUpdateFactory
import com.google.android.gms.maps.GoogleMap
import com.google.android.gms.maps.model.CameraPosition
import com.google.android.gms.maps.model.LatLng
import com.google.maps.android.compose.MapEffect
import com.google.maps.android.compose.MapsComposeExperimentalApi
import com.google.maps.android.compose.MarkerComposable
import com.google.maps.android.compose.rememberCameraPositionState
import com.google.maps.android.compose.rememberUpdatedMarkerState
import dev.roozbahani.trailmetrics.core.designsystem.component.ErrorSnackbarHost
import dev.roozbahani.trailmetrics.core.designsystem.theme.TrailMetricsTheme
import dev.roozbahani.trailmetrics.core.designsystem.theme.TrailSpacing
import dev.roozbahani.trailmetrics.core.designsystem.theme.trailColors
import dev.roozbahani.trailmetrics.core.error.RouteUiError
import dev.roozbahani.trailmetrics.core.error.stringRes
import dev.roozbahani.trailmetrics.core.map.RoutePolyline
import dev.roozbahani.trailmetrics.core.map.StartFinishMarker
import dev.roozbahani.trailmetrics.core.map.TrailGoogleMap
import dev.roozbahani.trailmetrics.core.map.TrailMapControls
import dev.roozbahani.trailmetrics.core.ui.perf.FirstMapFrameTrace
import dev.roozbahani.trailmetrics.core.ui.permission.rememberLocationPermissionRequest
import dev.roozbahani.trailmetrics.domain.model.ActivityType
import dev.roozbahani.trailmetrics.domain.model.Coordinates
import dev.roozbahani.trailmetrics.domain.model.RoutePoint
import dev.roozbahani.trailmetrics.domain.model.ThemeMode
import dev.roozbahani.trailmetrics.domain.model.UserProfile
import kotlinx.coroutines.launch
import org.koin.androidx.compose.koinViewModel

@Composable
fun RouteRoot(
    onStartTrackingClicked: (
        startPoint: Coordinates,
        plannedRoutePoints: List<Coordinates>,
        activityType: ActivityType
    ) -> Unit,
    bottomBar: @Composable () -> Unit = {}
) {
    val viewModel: RouteViewModel = koinViewModel()
    val state: RouteState by viewModel.state.collectAsStateWithLifecycle()
    val snackBarHostState = remember { SnackbarHostState() }
    val context = LocalContext.current
    var showProfileSheet: Boolean by remember { mutableStateOf(false) }
    val currentOnStartTrackingClicked by rememberUpdatedState(onStartTrackingClicked)

    val locationPermission = rememberLocationPermissionRequest(
        onGranted = { viewModel.onAction(RouteAction.LocationPermissionGranted) }
    )

    // Lint flags Context.getString on LocalContext.current because a value read in composition goes stale when the
    // Configuration changes. Here it is read once per event, when the snackbar is shown, and not kept in state.
    @Suppress("LocalContextGetResourceValueCall")
    LaunchedEffect(Unit) {
        viewModel.events.collect { event ->
            when (event) {
                is RouteEvent.ShowError -> {
                    // A child of this effect, so the next event is not held until the snackbar is
                    // dismissed; SnackbarHostState still shows queued messages one at a time, in order.
                    launch { snackBarHostState.showSnackbar(context.getString(event.error.stringRes)) }
                }

                RouteEvent.ShowNoConnection -> {
                    launch {
                        val result = snackBarHostState.showSnackbar(
                            message = context.getString(RouteUiError.NoConnection.stringRes),
                            actionLabel = context.getString(R.string.btn_retry),
                            duration = SnackbarDuration.Long
                        )
                        if (result == SnackbarResult.ActionPerformed) {
                            viewModel.onAction(RouteAction.GenerateRouteClicked)
                        }
                    }
                }

                is RouteEvent.RequestLocationPermission -> locationPermission.request()

                is RouteEvent.RequestUserProfile -> {
                    showProfileSheet = true
                }

                is RouteEvent.NavigateToTracking -> {
                    currentOnStartTrackingClicked(
                        event.startPoint,
                        event.plannedRoutePoints,
                        event.activityType
                    )
                }
            }
        }
    }

    RouteScreen(
        state = state,
        onAction = viewModel::onAction,
        snackBarHostState = snackBarHostState,
        showProfileSheet = showProfileSheet,
        onShowProfileSheetChange = { showProfileSheet = it },
        bottomBar = bottomBar
    )
}

@Composable
fun RouteScreen(
    state: RouteState,
    onAction: (RouteAction) -> Unit,
    snackBarHostState: SnackbarHostState,
    showProfileSheet: Boolean,
    onShowProfileSheetChange: (Boolean) -> Unit,
    bottomBar: @Composable () -> Unit = {}
) {
    val cameraPositionState = rememberCameraPositionState()
    val hapticFeedback = LocalHapticFeedback.current

    LaunchedEffect(state.startPoint) {
        state.startPoint?.let { coordinates ->
            cameraPositionState.position = CameraPosition.fromLatLngZoom(
                LatLng(coordinates.latitude, coordinates.longitude),
                DEFAULT_ZOOM
            )
        }
    }

    var googleMapRef by remember { mutableStateOf<GoogleMap?>(null) }

    // As on the tracking screen: CameraUpdateFactory throws until the Maps SDK is initialized, which a map
    // existing proves. Not saveable on purpose: after process death the flag must be false again, so the
    // restored plan is fitted.
    var planAlreadySeen by remember { mutableStateOf(false) }
    val displayMetrics = LocalContext.current.resources.displayMetrics

    LaunchedEffect(state.waypoints, googleMapRef) {
        if (googleMapRef == null) return@LaunchedEffect
        val isFitNeeded = isPlanFitNeeded(state.waypoints, planAlreadySeen)
        if (state.waypoints.isNotEmpty()) planAlreadySeen = true
        if (isFitNeeded) {
            // The screen size stands in for the map's, which may not be laid out yet (the size-less
            // newLatLngBounds overload throws then).
            cameraPositionState.animate(
                CameraUpdateFactory.newLatLngBounds(
                    planBounds(state.planPoints),
                    displayMetrics.widthPixels,
                    displayMetrics.heightPixels,
                    FIT_PADDING_PX
                )
            )
        }
    }

    if (showProfileSheet) {
        UserProfileBottomSheet(
            initialWeightKg = state.userProfile?.weightKg,
            themeMode = state.themeMode,
            themeModeError = state.themeModeError,
            onDismiss = { onShowProfileSheetChange(false) },
            onAction = onAction
        )
    }

    Scaffold(
        bottomBar = bottomBar
    ) { innerPadding ->
        BoxWithConstraints(
            modifier = Modifier
                .fillMaxSize()
                .padding(innerPadding)
        ) {
            // first_map_frame_ms ends at the map's first load, and a node with the loaded tag, after the map, tells a
            // benchmark that it has loaded: UI Automator sees no tag on the map (an Android view) or behind it.
            var isMapLoaded by remember { mutableStateOf(false) }
            val coroutineScope = rememberCoroutineScope()
            // The map keeps its Google logo above the panel: its bottom padding is the panel's height, the gap
            // above the panel and the margin below it, so the logo sits next to the zoom buttons.
            var panelHeightPx by remember { mutableIntStateOf(0) }
            val panelHeight = with(LocalDensity.current) { panelHeightPx.toDp() }
            TrailGoogleMap(
                controls = TrailMapControls(
                    contentPadding = PaddingValues(
                        start = BottomStackGap,
                        end = BottomStackGap,
                        bottom = panelHeight + BottomStackGap * 2
                    ),
                    zoomControlsEnabled = false
                ),
                cameraPositionState = cameraPositionState,
                onMapLoaded = {
                    FirstMapFrameTrace.end()
                    isMapLoaded = true
                },
                onMapLongClicked = { latLng ->
                    hapticFeedback.performHapticFeedback(HapticFeedbackType.LongPress)
                    onAction(
                        RouteAction.MapTapped(
                            Coordinates(latitude = latLng.latitude, longitude = latLng.longitude)
                        )
                    )
                }
            ) {
                state.startPoint?.let { startPoint ->
                    StartFinishMarker(
                        title = stringResource(CoreStrings.marker_title_start_finish),
                        coordinates = startPoint,
                    )
                }

                val waypointDescription = stringResource(R.string.cd_waypoint_marker)
                val waypointColor = MaterialTheme.trailColors.waypoint
                state.waypoints.forEach { point ->
                    // maps-compose draws the content below to a bitmap, so its semantics never reach TalkBack. The
                    // Maps SDK (play-services-maps 20.0.0) builds the marker's accessibility node from its title and
                    // snippet, not from contentDescription, so both carry the text. No info window opens: onClick
                    // returns true. The color is a key, because the bitmap is drawn again only when a key changes.
                    MarkerComposable(
                        waypointColor,
                        state = rememberUpdatedMarkerState(
                            position = LatLng(
                                point.coordinates.latitude,
                                point.coordinates.longitude
                            )
                        ),
                        contentDescription = waypointDescription,
                        title = waypointDescription,
                        onClick = {
                            onAction(RouteAction.WaypointRemoved(point))
                            true
                        }
                    ) {
                        Icon(
                            imageVector = Icons.Default.LocationOn,
                            contentDescription = waypointDescription,
                            tint = waypointColor,
                            modifier = Modifier.size(48.dp)
                        )
                    }
                }

                if (state.generatedRoute != null) {
                    RoutePolyline(points = state.generatedRoutePath)
                }

                // MapEffect is the only maps-compose hook that exposes the raw GoogleMap, which the camera
                // fit of a restored plan waits for.
                @OptIn(MapsComposeExperimentalApi::class)
                MapEffect(Unit) { map ->
                    googleMapRef = map
                }
            }
            if (isMapLoaded) Box(modifier = Modifier.size(1.dp).testTag(FirstMapFrameTrace.MAP_LOADED_TAG))

            if (state.startPoint == null) {
                CircularProgressIndicator(
                    modifier = Modifier.align(Alignment.Center)
                )
            }

            FilledIconButton(
                onClick = { onAction(RouteAction.ResetClicked) },
                colors = IconButtonDefaults.filledIconButtonColors(
                    containerColor = MaterialTheme.colorScheme.surface,
                    contentColor = MaterialTheme.colorScheme.primary
                ),
                modifier = Modifier
                    .align(Alignment.TopEnd)
                    .padding(16.dp)
                    .shadow(elevation = 4.dp, shape = CircleShape)
            ) {
                Icon(
                    imageVector = Icons.Default.Refresh,
                    contentDescription = stringResource(R.string.btn_reset_route)
                )
            }

            FilledIconButton(
                onClick = { onShowProfileSheetChange(true) },
                colors = IconButtonDefaults.filledIconButtonColors(
                    containerColor = MaterialTheme.colorScheme.surface,
                    contentColor = MaterialTheme.colorScheme.primary
                ),
                modifier = Modifier
                    .align(Alignment.TopStart)
                    .padding(16.dp)
                    .shadow(elevation = 4.dp, shape = CircleShape)
            ) {
                Icon(
                    imageVector = Icons.Filled.Person,
                    contentDescription = stringResource(R.string.cd_user_profile)
                )
            }

            RouteBottomStack(
                state = state,
                onAction = onAction,
                maxPanelHeight = maxHeight / 2,
                onPanelHeightChanged = { panelHeightPx = it },
                modifier = Modifier.align(Alignment.BottomCenter),
                zoomButtons = {
                    RouteZoomButtons(
                        // CameraUpdateFactory throws until the Maps SDK is initialized, which a map existing proves.
                        isEnabled = googleMapRef != null,
                        onZoomIn = {
                            coroutineScope.launch { cameraPositionState.animate(CameraUpdateFactory.zoomIn()) }
                        },
                        onZoomOut = {
                            coroutineScope.launch { cameraPositionState.animate(CameraUpdateFactory.zoomOut()) }
                        }
                    )
                }
            )

            ErrorSnackbarHost(
                hostState = snackBarHostState,
                modifier = Modifier.align(Alignment.TopCenter)
            )
        }
    }
}

// ModalBottomSheet is still ExperimentalMaterial3Api in material3 1.4.0; no stable replacement.
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun UserProfileBottomSheet(
    initialWeightKg: Double?,
    onDismiss: () -> Unit,
    onAction: (RouteAction) -> Unit,
    themeMode: ThemeMode? = null,
    themeModeError: RouteUiError? = null
) {
    val currentOnAction by rememberUpdatedState(onAction)
    // Not only in onDismiss: a recreated Activity (a rotation) closes the sheet without calling it.
    DisposableEffect(Unit) {
        onDispose { currentOnAction(RouteAction.ProfileSheetClosed) }
    }
    var weightInput: String by remember { mutableStateOf(initialWeightKg?.toString().orEmpty()) }
    LaunchedEffect(initialWeightKg) {
        if (weightInput.isEmpty() && initialWeightKg != null) {
            weightInput = initialWeightKg.toString()
        }
    }
    val validWeightKg: Double? = weightInput.toDoubleOrNull()?.takeIf { it > 0 }
    val context = LocalContext.current
    var isBrowserMissing by remember { mutableStateOf(false) }

    // The sheet is taller than half of a small phone, where it would otherwise open half way with Save out of sight.
    val sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true)

    ModalBottomSheet(onDismissRequest = onDismiss, sheetState = sheetState) {
        // Scrollable, so that Save stays reachable where the sheet is taller than the window (landscape, large text).
        Column(modifier = Modifier.verticalScroll(rememberScrollState()).padding(16.dp)) {
            Text(
                modifier = Modifier.align(Alignment.CenterHorizontally),
                text = stringResource(R.string.title_user_profile),
                style = MaterialTheme.typography.titleLarge
            )
            Spacer(Modifier.height(16.dp))
            OutlinedTextField(
                modifier = Modifier.fillMaxWidth(),
                value = weightInput,
                onValueChange = { weightInput = it },
                label = { Text(stringResource(R.string.label_weight_kg)) },
                keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal),
                singleLine = true
            )
            Spacer(Modifier.height(TrailSpacing.space4))
            ThemeModeSelector(
                selected = themeMode,
                onSelected = { onAction(RouteAction.ThemeModeSelected(it)) }
            )
            if (themeModeError != null) {
                Text(
                    text = stringResource(themeModeError.stringRes),
                    color = MaterialTheme.colorScheme.error,
                    style = MaterialTheme.typography.bodySmall,
                    modifier = Modifier
                        .padding(top = TrailSpacing.space1)
                        .semantics { liveRegion = LiveRegionMode.Polite }
                )
            }
            Spacer(Modifier.height(24.dp))
            Button(
                onClick = {
                    validWeightKg?.let { onAction(RouteAction.UserProfileSaved(it)) }
                    onDismiss()
                },
                enabled = validWeightKg != null,
                modifier = Modifier.fillMaxWidth()
            ) {
                Text(stringResource(R.string.btn_save))
            }
            Spacer(Modifier.height(8.dp))
            // Google Play's User Data policy wants the policy linked inside the app (owner decision of 2026-12-10).
            TextButton(
                onClick = { isBrowserMissing = !PrivacyPolicy.open(context) },
                modifier = Modifier.align(Alignment.CenterHorizontally)
            ) {
                Text(stringResource(R.string.btn_privacy_policy))
            }
            if (isBrowserMissing) {
                Text(
                    text = stringResource(R.string.msg_privacy_policy_no_browser, PrivacyPolicy.URL),
                    style = MaterialTheme.typography.bodySmall,
                    modifier = Modifier.align(Alignment.CenterHorizontally)
                )
            }
        }
    }
}

@Composable
fun StartTrackingPanel(
    selectedActivityType: ActivityType,
    onActivityTypeSelected: (ActivityType) -> Unit,
    onResetClicked: () -> Unit,
    onStartTrackingClicked: () -> Unit,
    modifier: Modifier = Modifier
) {
    Card(
        modifier = modifier
            .fillMaxWidth()
            .padding(horizontal = 16.dp),
        colors = CardDefaults.cardColors(
            containerColor = MaterialTheme.colorScheme.surfaceContainerHigh
        ),
        elevation = CardDefaults.cardElevation(defaultElevation = 4.dp)
    ) {
        Column {
            ActivityTypeSelector(
                selected = selectedActivityType,
                onSelected = onActivityTypeSelected,
                modifier = Modifier.padding(8.dp)
            )
            Row(
                modifier = Modifier
                    .align(Alignment.CenterHorizontally)
                    .padding(8.dp),
                horizontalArrangement = Arrangement.spacedBy(8.dp)
            ) {
                OutlinedButton(onClick = onResetClicked) {
                    Icon(imageVector = Icons.Filled.Refresh, contentDescription = null)
                    Spacer(Modifier.width(8.dp))
                    Text(stringResource(R.string.btn_reset_route))
                }
                Button(onClick = onStartTrackingClicked) {
                    Text(stringResource(R.string.btn_start_tracking))
                }
            }
        }
    }
}

@Composable
fun ActivityTypeSelector(
    selected: ActivityType,
    onSelected: (ActivityType) -> Unit,
    modifier: Modifier = Modifier
) {
    val options = ActivityType.entries

    SingleChoiceSegmentedButtonRow(modifier = modifier.fillMaxWidth()) {
        options.forEachIndexed { index, activityType ->
            SegmentedButton(
                selected = activityType == selected,
                onClick = { onSelected(activityType) },
                shape = SegmentedButtonDefaults.itemShape(index = index, count = options.count()),
                colors = SegmentedButtonDefaults.colors(
                    activeContainerColor = MaterialTheme.colorScheme.primary,
                    activeContentColor = MaterialTheme.colorScheme.onPrimary,
                    activeBorderColor = MaterialTheme.colorScheme.primary
                ),
                icon = {
                    Icon(
                        imageVector = iconFor(activityType),
                        contentDescription = null,
                        modifier = Modifier.size(SegmentedButtonDefaults.IconSize)
                    )
                },
                label = { Text(labelFor(activityType)) }
            )
        }
    }
}

@Composable
private fun labelFor(type: ActivityType): String = when (type) {
    ActivityType.Running -> stringResource(CoreStrings.activity_type_running)
    ActivityType.Cycling -> stringResource(CoreStrings.activity_type_cycling)
    ActivityType.Walking -> stringResource(CoreStrings.activity_type_walking)
}

private fun iconFor(type: ActivityType): ImageVector = when (type) {
    ActivityType.Running -> Icons.AutoMirrored.Filled.DirectionsRun
    ActivityType.Cycling -> Icons.AutoMirrored.Filled.DirectionsBike
    ActivityType.Walking -> Icons.AutoMirrored.Filled.DirectionsWalk
}

// Detekt counts private @Preview functions as unused; they are only used by the IDE preview.
@Suppress("UnusedPrivateMember")
@Preview(showBackground = true)
@Composable
private fun ActivityTypeSelectorPreview() {
    TrailMetricsTheme {
        var selected by remember { mutableStateOf(ActivityType.Running) }

        Box(modifier = Modifier.padding(16.dp)) {
            ActivityTypeSelector(
                selected = selected,
                onSelected = { selected = it }
            )
        }
    }
}

// Detekt counts private @Preview functions as unused; they are only used by the IDE preview.
@Suppress("UnusedPrivateMember")
@Preview(showBackground = true)
@Composable
private fun RouteScreenPreview() {
    val start = Coordinates(latitude = 52.52, longitude = 13.405)
    TrailMetricsTheme {
        RouteScreen(
            state = RouteState(
                startPoint = start,
                waypoints = listOf(
                    RoutePoint(Coordinates(latitude = 52.523, longitude = 13.401), order = 0),
                    RoutePoint(Coordinates(latitude = 52.525, longitude = 13.410), order = 1),
                    RoutePoint(Coordinates(latitude = 52.519, longitude = 13.412), order = 2)
                ),
                userProfile = UserProfile(weightKg = 70.0)
            ),
            onAction = {},
            snackBarHostState = remember { SnackbarHostState() },
            showProfileSheet = false,
            onShowProfileSheetChange = {}
        )
    }
}

private const val DEFAULT_ZOOM = 15f
private const val FIT_PADDING_PX = 120
private typealias CoreStrings = dev.roozbahani.trailmetrics.core.ui.R.string
