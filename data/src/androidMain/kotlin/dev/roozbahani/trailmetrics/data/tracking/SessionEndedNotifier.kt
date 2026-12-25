package dev.roozbahani.trailmetrics.data.tracking

import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.Context
import androidx.core.app.NotificationCompat
import dev.roozbahani.trailmetrics.data.R
import dev.roozbahani.trailmetrics.domain.model.SessionEndedByItself
import dev.roozbahani.trailmetrics.domain.model.TrackingState
import dev.roozbahani.trailmetrics.domain.tracking.TrackingSessionManager
import dev.roozbahani.trailmetrics.domain.util.Logger
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import java.util.concurrent.atomic.AtomicBoolean

/**
 * What the last attempt to post the notification came to; `null` in [SessionEndedNotifier.lastPostOutcome] before
 * any. No screen shows it (owner decision of 2026-12-03, `tm-robustness` "Known deviations"); a [Failed] post is also
 * logged at error level.
 */
enum class SessionEndedPostOutcome { Posted, NotificationsDisabled, Failed }

/**
 * What the last attempt to remove the notification came to; `null` in [SessionEndedNotifier.lastRemovalOutcome]
 * before any. A [Failed] removal may leave a stale notification.
 */
enum class SessionEndedRemovalOutcome { Removed, Failed }

/**
 * Tells the user that a session ended by itself at the end of its route: it posts "Route completed" for each
 * [TrackingSessionManager.sessionsEndedByItself] event, and removes it when the session leaves
 * [TrackingState.Finished] (Finish saved it, discard, a new session).
 *
 * It lives as long as the process: its own [scope], not the lifecycle scope of the tracking service, which is
 * destroyed at the moment of the event. It holds the application context only. The event is a channel-backed flow
 * that hands each event to one collector, so [start] collects once, however often it is called. The post and the
 * removal run under one lock, off the main thread, and a post re-reads the state under it: a session that already
 * left Finished posts nothing, so no post follows the removal for the same session, and an event that waited in the
 * channel posts nothing for another session's Finished ([SessionEndedByItself.finishedState]). The distance and the
 * time are formatted by [metricTexts] at the post, on [scope]'s thread, for the locale of that moment.
 */
class SessionEndedNotifier(
    context: Context,
    private val logger: Logger,
    private val metricTexts: NotificationMetricTexts,
    private val scope: CoroutineScope = CoroutineScope(SupervisorJob() + Dispatchers.Default)
) {
    private val appContext: Context = context.applicationContext
    private val started = AtomicBoolean(false)
    private val lock = Mutex()

    /** The event whose notification this process shows; `null` for none, or for one of an earlier process. Under [lock]. */
    private var shownEvent: SessionEndedByItself? = null

    @Volatile
    var lastPostOutcome: SessionEndedPostOutcome? = null
        private set

    @Volatile
    var lastRemovalOutcome: SessionEndedRemovalOutcome? = null
        private set

    /** Starts collecting [manager]'s event and state; does nothing when it already started. */
    fun start(manager: TrackingSessionManager) {
        if (!started.compareAndSet(false, true)) return
        scope.launch { manager.sessionsEndedByItself.collect { post(manager, it) } }
        scope.launch {
            var wasFinished = false
            manager.currentState.collect { state ->
                val isFinished = state is TrackingState.Finished
                // Only a transition out of Finished: a notification left by an earlier process stays until tapped.
                // One that this process posted is removed by its own [removeOnceLeft].
                if (wasFinished && !isFinished) cancelNotificationOf(event = null)
                wasFinished = isFinished
            }
        }
    }

    /** Removes the notification only while it is still the one of [event]: all sessions share one notification id. */
    private suspend fun cancelNotificationOf(event: SessionEndedByItself?) = lock.withLock {
        if (shownEvent !== event) return@withLock
        shownEvent = null
        try {
            notificationManager().cancel(NOTIFICATION_ID)
            lastRemovalOutcome = SessionEndedRemovalOutcome.Removed
        } catch (expected: CancellationException) {
            throw expected
        } catch (
            @Suppress("TooGenericExceptionCaught") // the collector must outlive any failure of the system service
            failure: Exception
        ) {
            lastRemovalOutcome = SessionEndedRemovalOutcome.Failed
            logger.debug(TAG, "Removing the session-ended notification failed: ${failure::class.simpleName}")
        }
    }

    private suspend fun post(manager: TrackingSessionManager, event: SessionEndedByItself) = lock.withLock {
        try {
            postLocked(manager, event)
        } catch (expected: CancellationException) {
            throw expected
        } catch (
            @Suppress("TooGenericExceptionCaught") // the collector must outlive any failure of the system service
            failure: Exception
        ) {
            lastPostOutcome = SessionEndedPostOutcome.Failed
            logger.error(TAG, "Posting the session-ended notification failed: ${failure::class.simpleName}")
        }
    }

    private fun postLocked(manager: TrackingSessionManager, event: SessionEndedByItself) {
        // Only for the session the event was raised for: a buffered event can meet another session's Finished.
        if (manager.currentState.value != event.finishedState) return
        val notificationManager = notificationManager()
        if (!notificationManager.areNotificationsEnabled()) {
            lastPostOutcome = SessionEndedPostOutcome.NotificationsDisabled
            logger.debug(TAG, "Notifications are off: the session-ended notification is not posted")
            return
        }
        notificationManager.createNotificationChannel(
            NotificationChannel(
                CHANNEL_ID,
                appContext.getString(R.string.session_end_notification_channel),
                NotificationManager.IMPORTANCE_DEFAULT
            )
        )
        val text = appContext.getString(
            R.string.session_end_notification_text,
            metricTexts.distance(event.distanceMeters),
            metricTexts.elapsedTime(event.elapsedMillis)
        )
        val notification = NotificationCompat.Builder(appContext, CHANNEL_ID)
            .setContentTitle(appContext.getString(R.string.session_end_notification_title))
            .setContentText(text)
            .setSmallIcon(R.drawable.ic_notif_location)
            .setContentIntent(buildOpenTrackingPendingIntent(appContext, OPEN_TRACKING_REQUEST_CODE))
            .setAutoCancel(true)
            .build()
        notificationManager.notify(NOTIFICATION_ID, notification)
        lastPostOutcome = SessionEndedPostOutcome.Posted
        shownEvent = event
        removeOnceLeft(manager, event)
    }

    /**
     * Removes the notification of [event]'s session when that session leaves Finished, also when it has left
     * already. The collector of [start] alone can miss it: `currentState` keeps only its latest value, so a Finished
     * that is left at once is never seen there.
     */
    private fun removeOnceLeft(manager: TrackingSessionManager, event: SessionEndedByItself) {
        scope.launch {
            manager.currentState.first { it != event.finishedState }
            cancelNotificationOf(event)
        }
    }

    private fun notificationManager(): NotificationManager =
        appContext.getSystemService(NotificationManager::class.java)

    internal companion object {
        const val NOTIFICATION_ID: Int = 3
        const val CHANNEL_ID = "session_end_channel"

        // Not 0 (Stop), 1 (the restart notice's launcher intent) or 2 (the foreground notification's body).
        const val OPEN_TRACKING_REQUEST_CODE: Int = 3
        private const val TAG = "SessionEndedNotifier"
    }
}
