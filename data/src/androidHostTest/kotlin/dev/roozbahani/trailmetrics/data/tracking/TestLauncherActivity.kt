package dev.roozbahani.trailmetrics.data.tracking

import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.ActivityInfo
import org.robolectric.Shadows.shadowOf

/** The launcher Activity of the app module, which the notifications' intents target. */
class TestLauncherActivity(private val context: Context) {

    fun register() {
        val launcherActivity = ComponentName(context.packageName, "${context.packageName}.MainActivity")
        shadowOf(context.packageManager).run {
            addOrUpdateActivity(
                ActivityInfo().apply {
                    packageName = launcherActivity.packageName
                    name = launcherActivity.className
                }
            )
            addIntentFilterForActivity(
                launcherActivity,
                IntentFilter(Intent.ACTION_MAIN).apply { addCategory(Intent.CATEGORY_LAUNCHER) }
            )
        }
    }
}
