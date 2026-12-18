package dev.roozbahani.trailmetrics.feature.route

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.size
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.rounded.OpenInNew
import androidx.compose.material3.Button
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.unit.dp
import dev.roozbahani.trailmetrics.core.designsystem.theme.TrailSpacing

/** The bottom padding of the profile sheet's content (`design/route/index.html`, the Android sheet). */
internal val SHEET_BOTTOM_PADDING = 28.dp

/** The profile sheet's Privacy Policy row: the label at the start, an open-in-browser icon at the end, 48 dp tall. */
@Composable
internal fun PrivacyPolicyRow(onClick: () -> Unit, modifier: Modifier = Modifier) {
    Row(
        modifier = modifier
            .fillMaxWidth()
            .heightIn(min = TrailSpacing.touchAndroid)
            .clickable(role = Role.Button, onClick = onClick),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.SpaceBetween
    ) {
        Text(text = stringResource(R.string.btn_privacy_policy), style = MaterialTheme.typography.bodyLarge)
        Icon(
            imageVector = Icons.AutoMirrored.Rounded.OpenInNew,
            contentDescription = null,
            tint = MaterialTheme.colorScheme.onSurfaceVariant,
            modifier = Modifier.size(ROUTE_ICON_SIZE)
        )
    }
}

/** Cancel and Save at the end of the profile sheet; both concern the weight only. */
@Composable
internal fun ProfileSheetButtons(
    isSaveEnabled: Boolean,
    onCancel: () -> Unit,
    onSave: () -> Unit,
    modifier: Modifier = Modifier
) {
    Row(
        modifier = modifier.fillMaxWidth(),
        horizontalArrangement = Arrangement.spacedBy(TrailSpacing.space2, Alignment.End)
    ) {
        TextButton(onClick = onCancel) {
            Text(stringResource(R.string.btn_cancel))
        }
        Button(onClick = onSave, enabled = isSaveEnabled) {
            Text(stringResource(R.string.btn_save))
        }
    }
}
