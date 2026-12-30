package dev.roozbahani.trailmetrics.feature.route

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.Person
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.FilledIconButton
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButtonDefaults
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Scaffold
import androidx.compose.material3.SnackbarHostState
import androidx.compose.material3.Text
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
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.tooling.preview.Preview
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.dp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LifecycleEventEffect
import androidx.lifecycle.compose.LifecycleStartEffect
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.google.android.gms.maps.CameraUpdateFactory
import com.google.android.gms.maps.GoogleMap
import com.google.android.gms.maps.model.CameraPosition
import com.google.android.gms.maps.model.LatLng
import com.google.maps.android.compose.MapEffect
import com.google.maps.android.compose.MapsComposeExperimentalApi
import com.google.maps.android.compose.rememberCameraPositionState
import dev.roozbahani.trailmetrics.core.designsystem.component.ErrorSnackbarHost
import dev.roozbahani.trailmetrics.core.designsystem.theme.TrailMetricsTheme
import dev.roozbahani.trailmetrics.core.designsystem.theme.TrailRadius
import dev.roozbahani.trailmetrics.core.designsystem.theme.TrailSpacing
import dev.roozbahani.trailmetrics.core.error.RouteUiError
import dev.roozbahani.trailmetrics.core.error.stringRes
import dev.roozbahani.trailmetrics.core.map.LocalMapKeeper
import dev.roozbahani.trailmetrics.core.map.MapCameraHistory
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
        onGranted = { viewModel.onAction(RouteAction.LocationPermissionGranted) },
        // The panel's banner offers Settings, so no settings dialog (O4).
        onRefused = { viewModel.onAction(RouteAction.LocationPermissionRefused) }
    )
    // Back from the system settings, where the user may have allowed location.
    LifecycleEventEffect(Lifecycle.Event.ON_RESUME) { viewModel.onAction(RouteAction.ScreenResumed) }
    LifecycleStartEffect(viewModel) {
        viewModel.onAction(RouteAction.ScreenShown)
        onStopOrDispose { viewModel.onAction(RouteAction.ScreenHidden) }
    }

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

                is RouteEvent.RequestLocationPermission -> locationPermission.request()

                is RouteEvent.OpenAppSettings -> locationPermission.openAppSettings()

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
    val mapKeeper = LocalMapKeeper.current
    val cameraHistory = remember(mapKeeper) { mapKeeper?.cameraHistory() ?: MapCameraHistory() }

    // A repeated route has a camera of its own (FitRepeatedRoute). Without its start point in the key, a Reset moves
    // the camera to the current location also when that is the point the line started at.
    val startPointToShow = state.startPoint.takeUnless { state.isRepeatedRoute }
    LaunchedEffect(startPointToShow) {
        val target = startPointToShow?.let { LatLng(it.latitude, it.longitude) }
        val isShown = target == cameraHistory.startPoint
        cameraHistory.startPoint = target
        if (target != null && !isShown) {
            cameraPositionState.position = CameraPosition.fromLatLngZoom(
                target,
                DEFAULT_ZOOM
            )
        }
    }

    var googleMapRef by remember { mutableStateOf<GoogleMap?>(null) }

    // As on the tracking screen: CameraUpdateFactory throws until the Maps SDK is initialized, which a map
    // existing proves.
    val displayMetrics = LocalContext.current.resources.displayMetrics

    LaunchedEffect(state.waypoints, googleMapRef) {
        if (googleMapRef == null) return@LaunchedEffect
        val isFitNeeded = isPlanFitNeeded(state.waypoints, cameraHistory.isPlanSeen)
        if (state.waypoints.isNotEmpty()) cameraHistory.isPlanSeen = true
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
            val density = LocalDensity.current
            val coveredBottom = with(density) { panelHeightPx.toDp() } + BottomStackGap * 2
            val mapSize = IntSize(constraints.maxWidth, constraints.maxHeight)
            TrailGoogleMap(
                controls = TrailMapControls(
                    contentPadding = PaddingValues(
                        start = BottomStackGap,
                        end = BottomStackGap,
                        bottom = coveredBottom
                    ),
                    zoomControlsEnabled = false
                ),
                cameraPositionState = cameraPositionState,
                onMapLoaded = {
                    FirstMapFrameTrace.end()
                    isMapLoaded = true
                },
                onMapClick = { latLng ->
                    onAction(
                        RouteAction.MapTapped(
                            Coordinates(latitude = latLng.latitude, longitude = latLng.longitude)
                        )
                    )
                }
            ) {
                state.startPointOnMap?.let { startPoint ->
                    StartFinishMarker(
                        title = stringResource(CoreStrings.marker_title_start_finish),
                        coordinates = startPoint,
                        ignoresTap = state.isRepeatedRoute
                    )
                }

                // The dashed preview while no route exists, then the route in its place
                // (design/route/spec.md#route.placing, #route.routed).
                if (state.generatedRoute != null) {
                    RoutePolyline(points = state.generatedRoutePath)
                } else if (state.previewPath.isNotEmpty()) {
                    RoutePreviewLine(points = state.previewPath)
                }

                if (state.isRepeatedRouteFitNeeded && panelHeightPx > 0) {
                    FitRepeatedRoute(
                        line = state.generatedRoutePath,
                        mapSize = mapSize,
                        coveredBottomPx = with(density) { coveredBottom.roundToPx() },
                        cameraPositionState = cameraPositionState,
                        onFitted = { onAction(RouteAction.RepeatedRouteFitted) }
                    )
                }

                val waypointDescription = stringResource(R.string.cd_waypoint_marker)
                state.waypoints.forEachIndexed { index, point ->
                    WaypointMarker(
                        point = point,
                        number = index + 1,
                        description = waypointDescription,
                        onClick = { onAction(RouteAction.WaypointRemoved(point)) }
                    )
                }

                // MapEffect is the only maps-compose hook that exposes the raw GoogleMap, which the camera
                // fit of a restored plan waits for.
                @OptIn(MapsComposeExperimentalApi::class)
                MapEffect(Unit) { map ->
                    googleMapRef = map
                }
            }
            if (isMapLoaded) Box(modifier = Modifier.size(1.dp).testTag(FirstMapFrameTrace.MAP_LOADED_TAG))

            // No location is coming while the permission is off: the panel's banner says so instead.
            if (state.startPoint == null && !state.isLocationPermissionOff) {
                CircularProgressIndicator(
                    modifier = Modifier.align(Alignment.Center)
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
                    // design/route/spec.md, "Layout": 48 dp on Android, drawn and touched (Material's default is 40).
                    .size(TrailSpacing.touchAndroid)
            ) {
                Icon(
                    imageVector = Icons.Rounded.Person,
                    contentDescription = stringResource(R.string.cd_user_profile),
                    modifier = Modifier.size(ROUTE_ICON_SIZE)
                )
            }

            state.streak?.let { streak ->
                StreakPill(
                    streak = streak,
                    modifier = Modifier
                        .align(Alignment.TopStart)
                        .padding(TrailSpacing.space4)
                        // Next to the profile button, space-2 from it.
                        .padding(start = TrailSpacing.touchAndroid + TrailSpacing.space2)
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
        // design/route/spec.md#route.profile-settings, laid out as design/route/index.html draws the Android sheet.
        Column(
            modifier = Modifier
                .verticalScroll(rememberScrollState())
                .padding(start = TrailSpacing.space5, end = TrailSpacing.space5, bottom = SHEET_BOTTOM_PADDING),
            verticalArrangement = Arrangement.spacedBy(TrailSpacing.space4)
        ) {
            Text(
                text = stringResource(R.string.title_profile_settings),
                style = MaterialTheme.typography.headlineSmall
            )
            OutlinedTextField(
                modifier = Modifier.fillMaxWidth(),
                value = weightInput,
                onValueChange = { weightInput = it },
                label = { Text(stringResource(R.string.label_weight_kg)) },
                supportingText = { Text(stringResource(R.string.helper_weight_calories)) },
                // design/route/index.html draws the field with radius-sm (Material's default is 4 dp).
                shape = RoundedCornerShape(TrailRadius.radiusSm),
                keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal),
                singleLine = true
            )
            Column {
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
            }
            // Google Play's User Data policy wants the policy linked inside the app (owner decision of 2026-12-10).
            PrivacyPolicyRow(onClick = { isBrowserMissing = !PrivacyPolicy.open(context) })
            if (isBrowserMissing) {
                Text(
                    text = stringResource(R.string.msg_privacy_policy_no_browser, PrivacyPolicy.URL),
                    style = MaterialTheme.typography.bodySmall
                )
            }
            // Save and Cancel concern the weight only: a theme was applied and saved when it was chosen.
            ProfileSheetButtons(
                isSaveEnabled = validWeightKg != null,
                onCancel = onDismiss,
                onSave = {
                    validWeightKg?.let { onAction(RouteAction.UserProfileSaved(it)) }
                    onDismiss()
                }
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
