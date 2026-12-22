package dev.roozbahani.trailmetrics.feature.route

import androidx.annotation.StringRes
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import dev.roozbahani.trailmetrics.core.designsystem.theme.TrailRadius
import dev.roozbahani.trailmetrics.core.designsystem.theme.TrailSpacing
import dev.roozbahani.trailmetrics.core.designsystem.theme.trailColors
import dev.roozbahani.trailmetrics.domain.streak.Streak
import dev.roozbahani.trailmetrics.domain.streak.StreakDeadline

/**
 * The streak pill (`design/route/spec.md`, "Streak"; `design/route/index.html`, `.streak`): the count of active days
 * and, on the last two days of the chain, when it ends. A screen reader reads it as one element, without the emoji.
 */
@Composable
internal fun StreakPill(streak: Streak, modifier: Modifier = Modifier) {
    Surface(
        modifier = modifier
            .heightIn(min = TrailSpacing.touchAndroid)
            .semantics(mergeDescendants = true) {},
        // Fully round at the default height; radius-full would cut into the texts of a tall pill at large text.
        shape = RoundedCornerShape(TrailRadius.radiusXl),
        color = MaterialTheme.colorScheme.surface,
        contentColor = MaterialTheme.colorScheme.onSurface,
        // elevation-1 of design/tokens.json is Material 3's level 1.
        shadowElevation = 1.dp
    ) {
        Row(
            modifier = Modifier.padding(horizontal = TrailSpacing.space4, vertical = TrailSpacing.space1),
            horizontalArrangement = Arrangement.spacedBy(TrailSpacing.space2),
            verticalAlignment = Alignment.CenterVertically
        ) {
            Text(
                text = stringResource(R.string.streak_emoji),
                style = MaterialTheme.typography.titleLarge,
                modifier = Modifier.clearAndSetSemantics {}
            )
            Column {
                // index.html draws 15/20 medium, which the type scale does not have: title-small is 14/20 medium.
                Text(
                    text = pluralStringResource(R.plurals.streak_active_days, streak.activeDays, streak.activeDays),
                    style = MaterialTheme.typography.titleSmall
                )
                streak.deadline.warningRes?.let { warning -> StreakWarning(text = stringResource(warning)) }
            }
        }
    }
}

@Composable
private fun StreakWarning(text: String) {
    Text(
        text = text,
        style = MaterialTheme.typography.labelMedium,
        color = MaterialTheme.trailColors.onWarningContainer,
        modifier = Modifier
            .background(
                color = MaterialTheme.trailColors.warningContainer,
                shape = RoundedCornerShape(TrailRadius.radiusFull)
            )
            .padding(horizontal = TrailSpacing.space2)
    )
}

@get:StringRes
private val StreakDeadline.warningRes: Int?
    get() = when (this) {
        StreakDeadline.NotNear -> null
        StreakDeadline.EndsTomorrow -> R.string.streak_ends_tomorrow
        StreakDeadline.EndsToday -> R.string.streak_ends_today
    }
