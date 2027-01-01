package dev.roozbahani.trailmetrics.data.tracking

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.Intent
import android.os.IBinder
import android.os.SystemClock
import androidx.lifecycle.LifecycleService
import androidx.lifecycle.lifecycleScope
import dev.roozbahani.trailmetrics.data.R
import dev.roozbahani.trailmetrics.domain.model.ActivityType
import dev.roozbahani.trailmetrics.domain.model.TrackingState
import dev.roozbahani.trailmetrics.domain.tracking.TrackingSessionManager
import dev.roozbahani.trailmetrics.domain.tracking.pauseFromNotification
import dev.roozbahani.trailmetrics.domain.tracking.resumeLiveOrStoredFromNotification
import dev.roozbahani.trailmetrics.domain.util.Logger
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import org.koin.core.component.KoinComponent
import org.koin.core.component.inject

class TrackingService : LifecycleService(), KoinComponent {

    // Not the manager itself: the first one to ask for it in a new process builds the database, off the main thread.
    private val lazyTrackingSessionManager by inject<OffMainLazy<TrackingSessionManager>>()

    private val logger by inject<Logger>()

    // Bound by the app over core-ui's formatter; resolved at the first metric text, it builds nothing heavy.
    private val metricTexts by inject<NotificationMetricTexts>()

    private var trackingStateObservationJob: Job? = null

    private val startsInOrder = Mutex()

    private val pace = TrackingNotificationPace()

    override fun onCreate() {
        super.onCreate()
        createNotificationChannel()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        super.onStartCommand(intent, flags, startId)
        // The two-argument form is enough at target 37: it passes FOREGROUND_SERVICE_TYPE_MANIFEST, so the service
        // runs with every type the manifest declares for it (`location`), and it is not deprecated. The typed form
        // is only needed to start with a subset of those types.
        startForeground(NOTIFICATION_ID, buildNotificationOfNow())
        when {
            // The system restarted the service after the process died: there is nothing to observe until
            // the stored session is restored, and it may turn out there is nothing at all.
            intent == null -> handleInOrder(startId) {}
            intent.action == ACTION_PAUSE_TRACKING -> handleInOrder(startId) { pauseFromNotification() }
            intent.action == ACTION_RESUME_TRACKING ->
                handleInOrder(startId) { resumeLiveOrStoredFromNotification() }
            else -> {
                getSystemService(NotificationManager::class.java).cancel(RESTORED_NOTIFICATION_ID)
                observeTrackingState()
            }
        }

        return START_STICKY
    }

    /**
     * Restores the session if there is none in this process, lets [answer] change it, and keeps the service only for a
     * live one. One start at a time, in the order they came: a button can be tapped while the manager is still built
     * or the session restored.
     */
    private fun handleInOrder(startId: Int, answer: suspend TrackingSessionManager.() -> Unit) {
        lifecycleScope.launch {
            startsInOrder.withLock {
                handleRestart(
                    isFollowed = trackingStateObservationJob?.isActive == true,
                    restore = {
                        val manager = lazyTrackingSessionManager.get()
                        manager.answer()
                        manager.restore()
                    },
                    logger = logger,
                    effects = StartEffects(startId)
                )
            }
        }
    }

    /**
     * The service ends only when the start [startId] is its latest: with a newer one, such as a second button tapped
     * meanwhile, what becomes of the service is decided there, and ending it here would lose that tap.
     */
    private inner class StartEffects(private val startId: Int) : RestartEffects {
        override fun stopService() {
            if (stopSelfResult(startId)) stopForeground(STOP_FOREGROUND_REMOVE)
        }

        override fun leaveNotice(notice: RestartNotice) {
            if (!stopSelfResult(startId)) return
            stopForeground(STOP_FOREGROUND_REMOVE)
            val text = restartNoticeText(this@TrackingService, notice, metricTexts)
            val notification =
                buildRestoredNotification(this@TrackingService, CHANNEL_ID, R.drawable.ic_notif_location, text)
            getSystemService(NotificationManager::class.java).notify(RESTORED_NOTIFICATION_ID, notification)
        }

        override fun keepTracking() = observeTrackingState()
    }

    private fun observeTrackingState() {
        if (trackingStateObservationJob?.isActive == true) return
        trackingStateObservationJob = lifecycleScope.launch { collectTrackingState() }
    }

    private suspend fun collectTrackingState() {
        val manager = lazyTrackingSessionManager.get()
        // The notifier outlives this service, so the route's end can still be told once the service is gone. Started
        // here, with the manager built off the main thread; idempotent. Absent only where a test composes no notifier.
        getKoin().getOrNull<SessionEndedNotifier>()?.start(manager)
        // A newer state takes the place of one that still waits for its turn.
        manager.currentState.collectLatest { state ->
            val activityType = manager.sessionDetails.value?.activityType
            delay(pace.waitMillis(state, activityType, SystemClock.elapsedRealtime()))
            val notification = buildNotification(state, activityType)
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

    /**
     * The state the session is in at this moment: every start posts the notification first, and a live session must not
     * look as if it were waiting until its state is collected. Without a manager there is no session yet.
     */
    private fun buildNotificationOfNow(): Notification {
        val manager = lazyTrackingSessionManager.getIfBuilt()
        return buildNotification(
            state = manager?.currentState?.value ?: TrackingState.Idle,
            activityType = manager?.sessionDetails?.value?.activityType
        )
    }

    /** For posting at once: [pace] counts from here. */
    private fun buildNotification(state: TrackingState, activityType: ActivityType?): Notification {
        pace.onPosted(state, activityType, SystemClock.elapsedRealtime())
        return buildTrackingNotification(this, CHANNEL_ID, state, activityType, metricTexts)
    }

    companion object {
        const val ACTION_STOP_TRACKING = "dev.roozbahani.trailmetrics.action.STOP_TRACKING"
        const val ACTION_OPEN_TRACKING = "dev.roozbahani.trailmetrics.action.OPEN_TRACKING"
        internal const val ACTION_PAUSE_TRACKING = "dev.roozbahani.trailmetrics.action.PAUSE_TRACKING"
        internal const val ACTION_RESUME_TRACKING = "dev.roozbahani.trailmetrics.action.RESUME_TRACKING"
        private const val NOTIFICATION_ID: Int = 1

        // Different from NOTIFICATION_ID, so onDestroy's cancel of the foreground notification cannot remove it.
        internal const val RESTORED_NOTIFICATION_ID: Int = 2
        private const val CHANNEL_ID = "tracking_channel"
    }
}
