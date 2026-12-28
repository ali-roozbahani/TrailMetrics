package dev.roozbahani.trailmetrics.feature.tracking

import android.app.Activity
import androidx.annotation.StringRes
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.core.app.ActivityCompat
import dev.roozbahani.trailmetrics.core.designsystem.theme.TrailRadius
import dev.roozbahani.trailmetrics.core.designsystem.theme.TrailSpacing
import dev.roozbahani.trailmetrics.core.error.RouteUiError
import dev.roozbahani.trailmetrics.core.error.stringRes
import dev.roozbahani.trailmetrics.core.ui.permission.LOCATION_PERMISSIONS

/** The message of `design/tracking/spec.md#tracking.not-started`: it stays as long as the state, unlike a snackbar. */
@Composable
internal fun NotStartedMessage(reason: NotStartedReason, modifier: Modifier = Modifier) {
    Surface(
        modifier = modifier.fillMaxWidth(),
        shape = RoundedCornerShape(TrailRadius.radiusSm),
        color = MaterialTheme.colorScheme.inverseSurface,
        contentColor = MaterialTheme.colorScheme.inverseOnSurface
    ) {
        Text(
            text = stringResource(reason.message),
            style = MaterialTheme.typography.bodyMedium,
            modifier = Modifier
                .padding(TrailSpacing.space4)
                .semantics { liveRegion = LiveRegionMode.Polite }
        )
    }
}

@get:StringRes
private val NotStartedReason.message: Int
    get() = when (this) {
        NotStartedReason.PermissionRefused -> R.string.msg_location_permission_off
        NotStartedReason.LocationUnavailable -> RouteUiError.LocationUnavailable.stringRes
        NotStartedReason.Failed -> RouteUiError.General.stringRes
    }

/**
 * Location was refused for good, so only the settings can change it. The same texts as `core-ui`'s own dialog, which
 * `rememberLocationPermissionRequest` does not show to a caller that asks to be told of the refusal.
 */
@Composable
internal fun LocationRefusedForGoodDialog(onOpenSettings: () -> Unit, onDismiss: () -> Unit) {
    AlertDialog(
        onDismissRequest = onDismiss,
        title = {
            HideStatusBarInLandscape()
            Text(stringResource(CoreStrings.permission_location_denied_title))
        },
        // On a low screen large text leaves less height than the message needs.
        text = {
            Text(
                stringResource(CoreStrings.permission_location_denied_text),
                Modifier.verticalScroll(rememberScrollState())
            )
        },
        confirmButton = {
            TextButton(onClick = onOpenSettings) {
                Text(stringResource(CoreStrings.permission_location_open_settings))
            }
        },
        dismissButton = {
            TextButton(onClick = onDismiss) { Text(stringResource(CoreStrings.permission_location_not_now)) }
        },
        properties = trackingDialogProperties()
    )
}

/** After a refusal: true when the system will not show its location request again. */
internal fun isLocationRefusedForGood(activity: Activity?): Boolean =
    activity == null || LOCATION_PERMISSIONS.none { permission ->
        ActivityCompat.shouldShowRequestPermissionRationale(activity, permission)
    }
