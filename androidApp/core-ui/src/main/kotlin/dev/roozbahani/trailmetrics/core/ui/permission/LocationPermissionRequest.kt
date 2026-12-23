package dev.roozbahani.trailmetrics.core.ui.permission

import android.Manifest
import android.app.Activity
import android.content.Context
import android.content.ContextWrapper
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.provider.Settings
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.Stable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import dev.roozbahani.trailmetrics.core.ui.R

/** The location permissions the app asks for, always together: the user may grant either. */
val LOCATION_PERMISSIONS: Array<String> = arrayOf(
    Manifest.permission.ACCESS_FINE_LOCATION,
    Manifest.permission.ACCESS_COARSE_LOCATION
)

/**
 * Asks for location with a prominent disclosure first; [request] is safe to call from a click or an event.
 * [openAppSettings] opens the app's details page in the system settings, where the user can allow location.
 */
@Stable
class LocationPermissionRequest internal constructor(
    private val onRequest: () -> Unit,
    private val onOpenAppSettings: () -> Unit
) {
    fun request() = onRequest()

    fun openAppSettings() = onOpenAppSettings()
}

/**
 * [onGranted] runs when location is granted: at once when it already is, or after the system request.
 * Shows, as needed, the disclosure dialog (with the rationale paragraph when the system says a rationale is due),
 * always before the system request. After a refusal by the system: with [onRefused], it runs and no dialog is shown,
 * because the caller offers its own way to the settings ([LocationPermissionRequest.openAppSettings]); without it, the
 * settings dialog shows after a permanent denial. Reads the permission state at each call; caches nothing.
 */
@Composable
fun rememberLocationPermissionRequest(
    onGranted: () -> Unit,
    onRefused: (() -> Unit)? = null
): LocationPermissionRequest {
    val context = LocalContext.current
    val currentContext by rememberUpdatedState(context)
    val currentOnGranted by rememberUpdatedState(onGranted)
    val currentOnRefused by rememberUpdatedState(onRefused)
    // Which dialog is open: view-local UI state, kept through a recreation. Never the permission state itself.
    var dialog by rememberSaveable { mutableStateOf(LocationPermissionDialog.None) }

    val launcher = rememberLauncherForActivityResult(
        contract = ActivityResultContracts.RequestMultiplePermissions()
    ) { results ->
        val onRefusedByCaller = currentOnRefused
        when {
            results.values.any { isGranted -> isGranted } -> currentOnGranted()
            // The caller shows the refusal and its way to the settings itself.
            onRefusedByCaller != null -> onRefusedByCaller()
            // Refused, and the system no longer shows its dialog for us: only the settings can change it.
            !isRationaleDue(currentContext) -> dialog = LocationPermissionDialog.PermanentlyDenied
            // Refused once: the next request shows the disclosure with the rationale.
            else -> Unit
        }
    }

    when (dialog) {
        LocationPermissionDialog.None -> Unit
        LocationPermissionDialog.Disclosure, LocationPermissionDialog.DisclosureWithRationale -> DisclosureDialog(
            showRationale = dialog == LocationPermissionDialog.DisclosureWithRationale,
            onContinue = {
                dialog = LocationPermissionDialog.None
                launcher.launch(LOCATION_PERMISSIONS)
            },
            onDismiss = { dialog = LocationPermissionDialog.None }
        )

        LocationPermissionDialog.PermanentlyDenied -> PermanentlyDeniedDialog(
            onOpenSettings = {
                dialog = LocationPermissionDialog.None
                openAppDetailsSettings(context)
            },
            onDismiss = { dialog = LocationPermissionDialog.None }
        )
    }

    return remember {
        LocationPermissionRequest(
            onRequest = {
                val current = currentContext
                dialog = when {
                    hasLocationPermission(current) -> {
                        currentOnGranted()
                        LocationPermissionDialog.None
                    }

                    isRationaleDue(current) -> LocationPermissionDialog.DisclosureWithRationale
                    else -> LocationPermissionDialog.Disclosure
                }
            },
            onOpenAppSettings = { openAppDetailsSettings(currentContext) }
        )
    }
}

private enum class LocationPermissionDialog { None, Disclosure, DisclosureWithRationale, PermanentlyDenied }

@Composable
private fun DisclosureDialog(showRationale: Boolean, onContinue: () -> Unit, onDismiss: () -> Unit) {
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text(stringResource(R.string.permission_location_disclosure_title)) },
        text = {
            // The disclosure is long: it scrolls on a small screen instead of pushing the buttons off it.
            Column(
                modifier = Modifier.verticalScroll(rememberScrollState()),
                verticalArrangement = Arrangement.spacedBy(12.dp)
            ) {
                if (showRationale) Text(stringResource(R.string.permission_location_rationale))
                Text(stringResource(R.string.permission_location_disclosure_text))
            }
        },
        confirmButton = {
            TextButton(onClick = onContinue) { Text(stringResource(R.string.permission_location_continue)) }
        },
        dismissButton = {
            TextButton(onClick = onDismiss) { Text(stringResource(R.string.permission_location_not_now)) }
        }
    )
}

@Composable
private fun PermanentlyDeniedDialog(onOpenSettings: () -> Unit, onDismiss: () -> Unit) {
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text(stringResource(R.string.permission_location_denied_title)) },
        text = { Text(stringResource(R.string.permission_location_denied_text)) },
        confirmButton = {
            TextButton(onClick = onOpenSettings) { Text(stringResource(R.string.permission_location_open_settings)) }
        },
        dismissButton = {
            TextButton(onClick = onDismiss) { Text(stringResource(R.string.permission_location_not_now)) }
        }
    )
}

internal fun hasLocationPermission(context: Context): Boolean = LOCATION_PERMISSIONS.any { permission ->
    ContextCompat.checkSelfPermission(context, permission) == PackageManager.PERMISSION_GRANTED
}

/** True when the system asks for an explanation before the next request; false when no Activity is found. */
private fun isRationaleDue(context: Context): Boolean {
    val activity = context.findActivity() ?: return false
    return LOCATION_PERMISSIONS.any { permission ->
        ActivityCompat.shouldShowRequestPermissionRationale(activity, permission)
    }
}

private tailrec fun Context.findActivity(): Activity? = when (this) {
    is Activity -> this
    is ContextWrapper -> baseContext.findActivity()
    else -> null
}

private fun openAppDetailsSettings(context: Context) {
    val intent = Intent(
        Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
        Uri.fromParts("package", context.packageName, null)
    )
    // Outside an Activity, starting one needs a new task.
    if (context.findActivity() == null) intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
    context.startActivity(intent)
}
