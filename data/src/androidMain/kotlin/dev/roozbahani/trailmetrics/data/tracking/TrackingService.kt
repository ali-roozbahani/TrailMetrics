package dev.roozbahani.trailmetrics.data.tracking

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Intent
import android.os.IBinder
import android.os.SystemClock
import androidx.core.app.NotificationCompat
import androidx.lifecycle.LifecycleService
import androidx.lifecycle.lifecycleScope
import dev.roozbahani.trailmetrics.data.R
import dev.roozbahani.trailmetrics.domain.model.TrackingState
import dev.roozbahani.trailmetrics.domain.model.displayedElapsedMillis
import dev.roozbahani.trailmetrics.domain.model.isWaitingForFirstFix
import dev.roozbahani.trailmetrics.domain.tracking.TrackingSessionManager
import dev.roozbahani.trailmetrics.domain.util.Logger
import kotlinx.coroutines.Job
import kotlinx.coroutines.launch
import org.koin.core.component.KoinComponent
import org.koin.core.component.inject

class TrackingService : LifecycleService(), KoinComponent {

    // Not the manager itself: the first one to ask for it in a new process builds the database, off the main thread.
    private val lazyTrackingSessionManager by inject<OffMainLazy<TrackingSessionManager>>()

    private val logger by inject<Logger>()

    // Bound by the app over core-ui's formatter; resolved at the first metric text, it builds nothing heavy.
    private val metricTexts by inject<NotificationMetricTexts>()

    private var trackingStateObservationJob: Job? = null

    override fun onCreate() {
        super.onCreate()
        createNotificationChannel()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        super.onStartCommand(intent, flags, startId)
        // The two-argument form is enough at target 37: it passes FOREGROUND_SERVICE_TYPE_MANIFEST, so the service
        // runs with every type the manifest declares for it (`location`), and it is not deprecated. The typed form
        // is only needed to start with a subset of those types.
        startForeground(NOTIFICATION_ID, buildNotification(TrackingState.Idle))
        if (intent == null) {
            // The system restarted the service after the process died: there is nothing to observe until
            // the stored session is restored, and it may turn out there is nothing at all.
            restoreAfterRestart()
        } else {
            getSystemService(NotificationManager::class.java).cancel(RESTORED_NOTIFICATION_ID)
            observeTrackingState()
        }

        return START_STICKY
    }

    private fun restoreAfterRestart() {
        trackingStateObservationJob?.cancel()
        trackingStateObservationJob = lifecycleScope.launch {
            handleRestart({ lazyTrackingSessionManager.get().restore() }, logger, restartEffects)
        }
    }

    private val restartEffects = object : RestartEffects {
        override fun stopService() {
            stopForeground(STOP_FOREGROUND_REMOVE)
            stopSelf()
        }

        override fun leaveNotice(notice: RestartNotice) {
            stopForeground(STOP_FOREGROUND_REMOVE)
            val text = restartNoticeText(this@TrackingService, notice, metricTexts)
            val notification =
                buildRestoredNotification(this@TrackingService, CHANNEL_ID, R.drawable.ic_notif_location, text)
            getSystemService(NotificationManager::class.java).notify(RESTORED_NOTIFICATION_ID, notification)
            stopSelf()
        }

        override suspend fun keepTracking() = collectTrackingState()
    }

    private fun observeTrackingState() {
        trackingStateObservationJob?.cancel()
        trackingStateObservationJob = lifecycleScope.launch { collectTrackingState() }
    }

    private suspend fun collectTrackingState() {
        val manager = lazyTrackingSessionManager.get()
        // The notifier outlives this service, so the route's end can still be told once the service is gone. Started
        // here, with the manager built off the main thread; idempotent. Absent only where a test composes no notifier.
        getKoin().getOrNull<SessionEndedNotifier>()?.start(manager)
        manager.currentState.collect { state ->
            val notification = buildNotification(state)
            val notificationManager = getSystemService(NotificationManager::class.java)
            notificationManager.notify(NOTIFICATION_ID, notification)
        }
    }

    override fun onDestroy() {
        // The lifecycle cancels lifecycleScope here, and the scope runs on the main thread, the thread of this
        // callback: no notify() is in flight afterwards, so nothing below can be undone by a late one.
        super.onDestroy()
        stopForeground(STOP_FOREGROUND_REMOVE)

        // Only the foreground notification: RESTORED_NOTIFICATION_ID outlives the service on purpose, it is
        // the one a restart leaves for the user to tap. stopForeground removes the foreground notification, as the
        // system expects of a service that ends; this cancel covers one that a state update posted on its own.
        val notificationManager = getSystemService(NotificationManager::class.java)
        notificationManager.cancel(NOTIFICATION_ID)
    }

    override fun onBind(intent: Intent): IBinder? {
        super.onBind(intent)
        return null
    }

    private fun createNotificationChannel() {
        val channel = NotificationChannel(
            CHANNEL_ID,
            getString(R.string.tracking_notification_channel),
            NotificationManager.IMPORTANCE_LOW
        )
        val notificationManager = getSystemService(NotificationManager::class.java)
        notificationManager.createNotificationChannel(channel)
    }

    private fun buildNotification(state: TrackingState): Notification {
        val builder = NotificationCompat.Builder(this, CHANNEL_ID)
        // Not while the session waits for its first fix, where the recorded time starts: the chronometer would run on.
        if (state is TrackingState.Tracking && !state.isWaitingForFirstFix()) {
            // The system chronometer counts from `when`, so the elapsed time advances with no notify(); the elapsed
            // is the one the screens show, so a notification re-posted at each fix does not jump.
            val elapsed = state.displayedElapsedMillis(SystemClock.elapsedRealtime())
            builder.setUsesChronometer(true).setShowWhen(true).setWhen(System.currentTimeMillis() - elapsed)
        }
        return builder
            .setContentTitle(getString(R.string.tracking_notification_title))
            .setContentText(trackingNotificationText(this, state, metricTexts))
            .setSmallIcon(R.drawable.ic_notif_location)
            .setContentIntent(buildOpenTrackingPendingIntent(this, OPEN_TRACKING_REQUEST_CODE))
            .addAction(0, getString(R.string.tracking_notification_stop), buildStopPendingIntent())
            .setOngoing(true)
            .build()
    }

    // Targets the app's launcher Activity (MainActivity, in the androidApp/app module, which `data` cannot name), not
    // this Service: Stop only pauses the session, and the stop sheet of the Tracking screen asks what becomes of it, so
    // the app has to come to the front, whether it is in the foreground, in the background or not running at all.
    // This service and its notification stay until the sheet is answered. That Activity is exported (it is the
    // launcher), so the intent carries the secret of StopTrackingAuthorization: without it any app could send the same
    // action.
    private fun buildStopPendingIntent(): PendingIntent {
        val stopIntent = launchIntent(this).apply {
            action = ACTION_STOP_TRACKING
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or
                Intent.FLAG_ACTIVITY_CLEAR_TOP or
                Intent.FLAG_ACTIVITY_SINGLE_TOP
        }
        StopTrackingAuthorization.authorize(stopIntent)
        return PendingIntent.getActivity(
            this, 0, stopIntent, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
    }

    companion object {
        const val ACTION_STOP_TRACKING = "dev.roozbahani.trailmetrics.action.STOP_TRACKING"
        const val ACTION_OPEN_TRACKING = "dev.roozbahani.trailmetrics.action.OPEN_TRACKING"
        private const val NOTIFICATION_ID: Int = 1

        // Different from NOTIFICATION_ID, so onDestroy's cancel of the foreground notification cannot remove it.
        internal const val RESTORED_NOTIFICATION_ID: Int = 2
        // Not 0 (Stop) and not 1 (the restart notice's launcher intent).
        private const val OPEN_TRACKING_REQUEST_CODE: Int = 2
        private const val CHANNEL_ID = "tracking_channel"
    }
}
