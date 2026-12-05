package dev.roozbahani.trailmetrics.data.tracking

import android.content.Context
import dev.roozbahani.trailmetrics.data.R

/** The text of [notice], from the string resources of `data` (`restart_notice_*`), the distance from [metricTexts]. */
internal fun restartNoticeText(context: Context, notice: RestartNotice, metricTexts: NotificationMetricTexts): String =
    when (notice) {
        is RestartNotice.Paused ->
            context.getString(R.string.restart_notice_paused, metricTexts.distance(notice.distanceMeters))
        RestartNotice.Finished -> context.getString(R.string.restart_notice_finished)
        RestartNotice.RestoreFailed -> context.getString(R.string.restart_notice_restore_failed)
    }
