package dev.roozbahani.trailmetrics.feature.history

import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.ArrowBack
import androidx.compose.material.icons.rounded.Delete
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.FilledIconButton
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButtonDefaults
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Scaffold
import androidx.compose.material3.SnackbarHost
import androidx.compose.material3.SnackbarHostState
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.platform.LocalResources
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.tooling.preview.Preview
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.dp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LifecycleEventEffect
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import dev.roozbahani.trailmetrics.core.designsystem.theme.TrailMetricsTheme
import dev.roozbahani.trailmetrics.core.designsystem.theme.TrailSpacing
import dev.roozbahani.trailmetrics.core.error.stringRes
import dev.roozbahani.trailmetrics.domain.model.ActivityRecord
import dev.roozbahani.trailmetrics.domain.model.ActivityType
import dev.roozbahani.trailmetrics.domain.model.Coordinates
import kotlinx.coroutines.launch
import org.koin.androidx.compose.koinViewModel
import org.koin.core.parameter.parametersOf

@Composable
fun DetailsRoot(
    activityId: Long,
    onNavigateBack: () -> Unit = {},
    onOpenRoute: () -> Unit = {}
) {
    val viewModel: DetailsViewModel = koinViewModel(parameters = { parametersOf(activityId) })
    val state: DetailsState by viewModel.state.collectAsStateWithLifecycle()
    val snackBarHostState = remember { SnackbarHostState() }
    val resources = LocalResources.current
    val currentOnNavigateBack by rememberUpdatedState(onNavigateBack)
    val currentOnOpenRoute by rememberUpdatedState(onOpenRoute)

    LifecycleEventEffect(Lifecycle.Event.ON_START) { viewModel.onAction(DetailsAction.ScreenShown) }

    LaunchedEffect(Unit) {
        viewModel.events.collect { event ->
            when (event) {
                DetailsEvent.Deleted -> currentOnNavigateBack()
                DetailsEvent.OpenRoute -> currentOnOpenRoute()
                is DetailsEvent.ShowError -> {
                    // A child of this effect, so the next event is not held until the snackbar is
                    // dismissed; SnackbarHostState still shows queued messages one at a time, in order.
                    launch { snackBarHostState.showSnackbar(resources.getString(event.error.stringRes)) }
                }
            }
        }
    }

    DetailsScreen(
        state = state,
        onAction = viewModel::onAction,
        onNavigateBack = onNavigateBack,
        snackBarHostState = snackBarHostState
    )
}

@Composable
fun DetailsScreen(
    state: DetailsState,
    onAction: (DetailsAction) -> Unit,
    onNavigateBack: () -> Unit,
    snackBarHostState: SnackbarHostState
) {
    val activity = state.activity
    var showDeleteConfirmation by remember { mutableStateOf(false) }
    var panelHeightPx by remember { mutableIntStateOf(0) }
    val panelHeight = with(LocalDensity.current) { panelHeightPx.toDp() }

    Scaffold(
        snackbarHost = {
            // Above the panel; with no panel (loading, not found) at the bottom.
            val panelSpace = if (panelHeightPx > 0) panelHeight + PANEL_BOTTOM_MARGIN else 0.dp
            SnackbarHost(hostState = snackBarHostState, modifier = Modifier.padding(bottom = panelSpace))
        }
    ) { innerPadding ->
        BoxWithConstraints(modifier = Modifier.fillMaxSize()) {
            when {
                state.isLoading -> {
                    CircularProgressIndicator(modifier = Modifier.align(Alignment.Center))
                }

                activity != null -> {
                    // Drawn once the panel is measured: the map then starts with its padding and its camera in place.
                    if (panelHeightPx > 0) {
                        DetailsMap(
                            activity = activity,
                            size = IntSize(constraints.maxWidth, constraints.maxHeight),
                            coveredByScreen = coveredByScreen(innerPadding, panelHeight)
                        )
                    }
                    DetailsPanel(
                        activity = activity,
                        onRepeatRouteClicked = { onAction(DetailsAction.RepeatRouteClicked) },
                        modifier = Modifier
                            .align(Alignment.BottomCenter)
                            .padding(innerPadding)
                            .padding(start = PANEL_SIDE_MARGIN, end = PANEL_SIDE_MARGIN, bottom = PANEL_BOTTOM_MARGIN)
                            .heightIn(max = maxHeight / 2)
                            .onSizeChanged { panelHeightPx = it.height }
                    )
                    CornerButton(
                        icon = Icons.Rounded.Delete,
                        contentDescription = stringResource(R.string.cd_delete_activity),
                        contentColor = MaterialTheme.colorScheme.error,
                        onClick = { showDeleteConfirmation = true },
                        modifier = Modifier.align(Alignment.TopEnd).padding(innerPadding)
                    )
                }

                else -> {
                    Text(
                        text = stringResource(R.string.msg_activity_not_found),
                        modifier = Modifier.align(Alignment.Center).padding(innerPadding)
                    )
                }
            }
            if (!state.isLoading) {
                CornerButton(
                    icon = Icons.AutoMirrored.Rounded.ArrowBack,
                    contentDescription = stringResource(R.string.cd_navigate_back),
                    contentColor = MaterialTheme.colorScheme.onSurface,
                    onClick = onNavigateBack,
                    modifier = Modifier.align(Alignment.TopStart).padding(innerPadding)
                )
            }
        }
    }

    if (showDeleteConfirmation) {
        DeleteActivityDialog(
            onConfirm = {
                showDeleteConfirmation = false
                onAction(DetailsAction.DeleteConfirmed)
            },
            onDismiss = { showDeleteConfirmation = false }
        )
    }
}

/** What covers the map's edges: the bars, the buttons at the top and the panel at the bottom, each with its margin. */
@Composable
private fun coveredByScreen(bars: PaddingValues, panelHeight: Dp): PaddingValues {
    val direction = LocalLayoutDirection.current
    return PaddingValues.Absolute(
        left = bars.calculateLeftPadding(direction) + PANEL_SIDE_MARGIN,
        top = bars.calculateTopPadding() + CORNER_BUTTON_TOP + TrailSpacing.touchAndroid + TrailSpacing.space2,
        right = bars.calculateRightPadding(direction) + PANEL_SIDE_MARGIN,
        bottom = bars.calculateBottomPadding() + PANEL_BOTTOM_MARGIN + panelHeight + TrailSpacing.space2
    )
}

/** A round button over a top corner of the map (`design/history/spec.md`, "Detail panel"). */
@Composable
private fun CornerButton(
    icon: ImageVector,
    contentDescription: String,
    contentColor: Color,
    onClick: () -> Unit,
    modifier: Modifier = Modifier
) {
    FilledIconButton(
        onClick = onClick,
        colors = IconButtonDefaults.filledIconButtonColors(
            containerColor = MaterialTheme.colorScheme.surface,
            contentColor = contentColor
        ),
        modifier = modifier
            .padding(horizontal = TrailSpacing.space4)
            .padding(top = CORNER_BUTTON_TOP)
            // elevation-1 of design/tokens.json is Material 3's level 1.
            .shadow(elevation = 1.dp, shape = CircleShape)
            .size(TrailSpacing.touchAndroid)
    ) {
        Icon(imageVector = icon, contentDescription = contentDescription)
    }
}

// Detekt counts private @Preview functions as unused; they are only used by the IDE preview.
@Suppress("UnusedPrivateMember")
@Preview(showBackground = true)
@Composable
private fun DetailsScreenPreview() {
    val path = listOf(
        Coordinates(latitude = 52.520, longitude = 13.405),
        Coordinates(latitude = 52.523, longitude = 13.401),
        Coordinates(latitude = 52.525, longitude = 13.410),
        Coordinates(latitude = 52.520, longitude = 13.405)
    )
    TrailMetricsTheme {
        DetailsScreen(
            state = DetailsState(
                activity = ActivityRecord(
                    id = 1L,
                    activityType = ActivityType.Running,
                    startedAtEpochMillis = 1_758_000_000_000L,
                    endedAtEpochMillis = 1_758_001_800_000L,
                    distanceMeters = 5_230.0,
                    durationMillis = 1_800_000L,
                    averageSpeedMetersPerSecond = 2.9f,
                    calories = 412.0,
                    plannedRoutePoints = path,
                    actualPath = path,
                    snapshotFilePath = null
                ),
                isLoading = false
            ),
            onAction = {},
            onNavigateBack = {},
            snackBarHostState = remember { SnackbarHostState() }
        )
    }
}

private val PANEL_SIDE_MARGIN = TrailSpacing.space3
private val PANEL_BOTTOM_MARGIN = TrailSpacing.space4
private val CORNER_BUTTON_TOP = TrailSpacing.space3
