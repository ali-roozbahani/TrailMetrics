package dev.roozbahani.trailmetrics.feature.tracking

import androidx.annotation.StringRes
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.BottomSheetDefaults
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.FilledTonalButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.SheetValue
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import dev.roozbahani.trailmetrics.core.designsystem.theme.TrailRadius
import dev.roozbahani.trailmetrics.core.designsystem.theme.TrailSpacing
import dev.roozbahani.trailmetrics.core.error.stringRes
import dev.roozbahani.trailmetrics.core.ui.format.rememberMetricTexts
import dev.roozbahani.trailmetrics.domain.model.MIN_SAVEABLE_DISTANCE_METERS

/**
 * `design/tracking/spec.md#tracking.stop-sheet` and `#tracking.stop-sheet-short`, over the Paused session of [state].
 * While [isSaving] no button can be tapped and the sheet cannot be closed: the session being saved must not change.
 */
@OptIn(ExperimentalMaterial3Api::class) // Material 3 has no stable modal bottom sheet.
@Composable
internal fun StopSheet(
    state: TrackingScreenState,
    isSaving: Boolean,
    /** Null for Material's own. */
    maxWidth: Dp?,
    onSave: () -> Unit,
    onDiscard: () -> Unit,
    onAction: (TrackingAction) -> Unit
) {
    val currentIsSaving by rememberUpdatedState(isSaving)
    // One instance for the sheet's lifetime: a new one would make a new sheet state, and the sheet would open again.
    val canChangeTo = remember { { value: SheetValue -> value != SheetValue.Hidden || !currentIsSaving } }
    val sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true, confirmValueChange = canChangeTo)

    // A swipe down that was still moving the sheet out when Save was tapped: the sheet stays, for a save that fails.
    LaunchedEffect(isSaving) {
        if (isSaving) sheetState.show()
    }

    ModalBottomSheet(
        // Material calls it for system back even when the sheet refused to close.
        onDismissRequest = { if (!currentIsSaving) onAction(TrackingAction.CloseStopSheet) },
        sheetState = sheetState,
        sheetMaxWidth = maxWidth ?: BottomSheetDefaults.SheetMaxWidth,
        shape = RoundedCornerShape(topStart = TrailRadius.radiusXl, topEnd = TrailRadius.radiusXl),
        containerColor = MaterialTheme.colorScheme.surfaceContainer
    ) {
        HideStatusBarInLandscape()
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .verticalScroll(rememberScrollState())
                .padding(start = TrailSpacing.space4, end = TrailSpacing.space4, bottom = TrailSpacing.space5),
            verticalArrangement = Arrangement.spacedBy(TrailSpacing.space2)
        ) {
            StopSheetTexts(state)
            if (state.canSaveFromStopSheet) {
                Button(onClick = onSave, enabled = !isSaving, modifier = SheetButtonModifier) {
                    SheetButtonLabel(R.string.btn_stop_sheet_save)
                }
            }
            FilledTonalButton(
                onClick = { onAction(TrackingAction.Resume) },
                enabled = !isSaving,
                modifier = SheetButtonModifier
            ) {
                SheetButtonLabel(R.string.btn_tracking_resume)
            }
            TextButton(
                onClick = onDiscard,
                enabled = !isSaving,
                colors = ButtonDefaults.textButtonColors(contentColor = MaterialTheme.colorScheme.error),
                modifier = SheetButtonModifier
            ) {
                SheetButtonLabel(R.string.btn_tracking_discard)
            }
        }
    }
}

@Composable
private fun StopSheetTexts(state: TrackingScreenState) {
    val metricTexts = rememberMetricTexts()
    Text(
        text = stringResource(R.string.title_stop_sheet),
        style = MaterialTheme.typography.titleLarge.copy(fontWeight = FontWeight.Medium),
        textAlign = TextAlign.Center,
        modifier = Modifier.fillMaxWidth()
    )
    state.currentMetrics?.let { metrics ->
        SheetLine(
            stringResource(
                R.string.msg_stop_sheet_summary,
                metricTexts.distance(metrics.distanceMeters),
                metricTexts.elapsedTime(metrics.elapsedMillis)
            )
        )
    }
    if (!state.canSaveFromStopSheet) {
        SheetLine(
            stringResource(
                R.string.msg_stop_sheet_too_short,
                metricTexts.distanceRoundedUp(MIN_SAVEABLE_DISTANCE_METERS)
            )
        )
    }
    state.stopSheetError?.let { error ->
        SheetLine(
            text = stringResource(error.stringRes),
            color = MaterialTheme.colorScheme.error,
            modifier = Modifier.semantics { liveRegion = LiveRegionMode.Polite }
        )
    }
}

@Composable
private fun SheetLine(
    text: String,
    modifier: Modifier = Modifier,
    color: Color = MaterialTheme.colorScheme.onSurfaceVariant
) {
    Text(
        text = text,
        style = MaterialTheme.typography.bodyMedium,
        color = color,
        textAlign = TextAlign.Center,
        modifier = modifier.fillMaxWidth()
    )
}

@Composable
private fun SheetButtonLabel(@StringRes label: Int) {
    Text(text = stringResource(label), style = MaterialTheme.typography.titleMedium)
}

private val SheetButtonModifier = Modifier.fillMaxWidth().heightIn(min = 56.dp)
