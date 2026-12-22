package dev.roozbahani.trailmetrics.feature.history

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.WindowInsetsSides
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.only
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.systemBars
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Scaffold
import androidx.compose.material3.SnackbarHost
import androidx.compose.material3.SnackbarHostState
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.platform.LocalResources
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.tooling.preview.Preview
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import dev.roozbahani.trailmetrics.core.designsystem.theme.TrailMetricsTheme
import dev.roozbahani.trailmetrics.core.designsystem.theme.TrailSpacing
import dev.roozbahani.trailmetrics.core.error.stringRes
import dev.roozbahani.trailmetrics.core.ui.format.rememberMetricTexts
import dev.roozbahani.trailmetrics.domain.model.ActivitySummary
import dev.roozbahani.trailmetrics.domain.model.ActivityType
import kotlinx.coroutines.launch
import org.koin.androidx.compose.koinViewModel
import java.util.TimeZone

@Composable
fun HistoryRoot(
    onActivityClicked: (activityId: Long) -> Unit,
    onGoToRouteClicked: () -> Unit,
    bottomBar: @Composable () -> Unit = {}
) {
    val viewModel: HistoryViewModel = koinViewModel()
    val state: HistoryState by viewModel.state.collectAsStateWithLifecycle()
    val snackBarHostState = remember { SnackbarHostState() }
    val resources = LocalResources.current
    val currentOnActivityClicked by rememberUpdatedState(onActivityClicked)
    val currentOnGoToRouteClicked by rememberUpdatedState(onGoToRouteClicked)

    LaunchedEffect(Unit) {
        viewModel.events.collect { event ->
            when (event) {
                is HistoryEvent.NavigateToDetails -> currentOnActivityClicked(event.activityId)
                HistoryEvent.NavigateToRoute -> currentOnGoToRouteClicked()
                is HistoryEvent.ShowError -> {
                    // A child of this effect, so the next event is not held until the snackbar is
                    // dismissed; SnackbarHostState still shows queued messages one at a time, in order.
                    launch { snackBarHostState.showSnackbar(resources.getString(event.error.stringRes)) }
                }
            }
        }
    }

    HistoryScreen(
        state = state,
        onAction = viewModel::onAction,
        snackBarHostState = snackBarHostState,
        bottomBar = bottomBar
    )
}

@Composable
fun HistoryScreen(
    state: HistoryState,
    onAction: (HistoryAction) -> Unit,
    snackBarHostState: SnackbarHostState,
    bottomBar: @Composable () -> Unit = {}
) {
    var activityPendingDelete by remember { mutableStateOf<ActivitySummary?>(null) }

    Scaffold(
        topBar = { HistoryTitle() },
        bottomBar = bottomBar,
        snackbarHost = { SnackbarHost(snackBarHostState) }
    ) { innerPadding ->
        Box(modifier = Modifier.fillMaxSize()) {
            when {
                state.isLoading -> {
                    CircularProgressIndicator(modifier = Modifier.align(Alignment.Center).padding(innerPadding))
                }

                state.isEmpty -> {
                    HistoryEmptyState(
                        onGoToRouteClicked = { onAction(HistoryAction.GoToRouteClicked) },
                        modifier = Modifier.padding(innerPadding)
                    )
                }

                else -> {
                    ActivityList(
                        activities = state.activities,
                        pendingDeleteId = activityPendingDelete?.id,
                        onActivityClicked = { onAction(HistoryAction.ActivityClicked(it.id)) },
                        onDeleteRequested = { activityPendingDelete = it },
                        insets = innerPadding
                    )
                }
            }
        }
    }

    if (activityPendingDelete != null) {
        DeleteActivityDialog(
            onConfirm = {
                // Read here and cleared first: a second tap before the dialog is gone finds nothing to delete.
                val confirmed = activityPendingDelete
                activityPendingDelete = null
                if (confirmed != null) onAction(HistoryAction.DeleteConfirmed(confirmed))
            },
            onDismiss = { activityPendingDelete = null }
        )
    }
}

/** The title stays while the list scrolls under it (`design/history/index.html`, `.title`). */
@Composable
private fun HistoryTitle() {
    Text(
        text = stringResource(R.string.title_history),
        modifier = Modifier
            .fillMaxWidth()
            .background(MaterialTheme.colorScheme.background)
            .windowInsetsPadding(WindowInsets.systemBars.only(WindowInsetsSides.Top + WindowInsetsSides.Horizontal))
            .padding(horizontal = TrailSpacing.space4, vertical = TrailSpacing.space2)
            .semantics { heading() },
        style = MaterialTheme.typography.titleLarge
    )
}

/** The activities under a header per month (`design/history/spec.md#history.list`). */
@Composable
private fun ActivityList(
    activities: List<ActivitySummary>,
    pendingDeleteId: Long?,
    onActivityClicked: (ActivitySummary) -> Unit,
    onDeleteRequested: (ActivitySummary) -> Unit,
    insets: PaddingValues
) {
    val timeZone = TimeZone.getDefault()
    val sections = remember(activities, timeZone) { monthSections(activities, timeZone.toZoneId()) }
    val dateTexts = rememberActivityDateTexts(timeZone)
    val metricTexts = rememberMetricTexts()
    val texts = remember(dateTexts, metricTexts) { ActivityTexts(dates = dateTexts, metrics = metricTexts) }

    LazyColumn(
        // The insets are the list's content padding, so it scrolls under the bars.
        contentPadding = listContentPadding(insets),
        modifier = Modifier.fillMaxSize(),
        verticalArrangement = Arrangement.spacedBy(TrailSpacing.space3)
    ) {
        sections.forEach { section ->
            item(key = section.month.toString(), contentType = ListItemType.MonthHeader) {
                MonthHeader(text = dateTexts.month(section.activities.first().startedAtEpochMillis))
            }
            items(
                items = section.activities,
                key = { activity -> activity.id },
                contentType = { ListItemType.Activity }
            ) { activity ->
                SwipeToDelete(
                    isDeletePending = pendingDeleteId == activity.id,
                    onDeleteRequested = { onDeleteRequested(activity) },
                    shape = ActivityCardShape
                ) {
                    ActivityCard(
                        activity = activity,
                        texts = texts,
                        onClick = { onActivityClicked(activity) },
                        onDeleteRequested = { onDeleteRequested(activity) }
                    )
                }
            }
        }
    }
}

private enum class ListItemType { MonthHeader, Activity }

@Composable
private fun MonthHeader(text: String) {
    Text(
        text = text,
        modifier = Modifier
            .padding(start = TrailSpacing.space1, top = TrailSpacing.space2, end = TrailSpacing.space1)
            .semantics { heading() },
        style = MaterialTheme.typography.titleSmall,
        color = MaterialTheme.colorScheme.onSurfaceVariant
    )
}

@Composable
private fun listContentPadding(insets: PaddingValues): PaddingValues {
    val direction = LocalLayoutDirection.current
    return PaddingValues.Absolute(
        left = insets.calculateLeftPadding(direction) + TrailSpacing.space4,
        top = insets.calculateTopPadding() + TrailSpacing.space2,
        right = insets.calculateRightPadding(direction) + TrailSpacing.space4,
        bottom = insets.calculateBottomPadding() + TrailSpacing.space4
    )
}

// Detekt counts private @Preview functions as unused; they are only used by the IDE preview.
@Suppress("UnusedPrivateMember")
@Preview(showBackground = true)
@Composable
private fun HistoryScreenPreview() {
    TrailMetricsTheme {
        HistoryScreen(
            state = HistoryState(
                activities = listOf(
                    ActivitySummary(
                        id = 1L,
                        activityType = ActivityType.Running,
                        startedAtEpochMillis = 1_758_000_000_000L,
                        distanceMeters = 5_230.0,
                        durationMillis = 1_800_000L,
                        calories = 412.0,
                        snapshotFilePath = null
                    ),
                    ActivitySummary(
                        id = 2L,
                        activityType = ActivityType.Cycling,
                        startedAtEpochMillis = 1_758_100_000_000L,
                        distanceMeters = 21_400.0,
                        durationMillis = 3_600_000L,
                        calories = null,
                        snapshotFilePath = null
                    )
                ),
                isLoading = false
            ),
            onAction = {},
            snackBarHostState = remember { SnackbarHostState() }
        )
    }
}

typealias CoreStrings = dev.roozbahani.trailmetrics.core.ui.R.string
