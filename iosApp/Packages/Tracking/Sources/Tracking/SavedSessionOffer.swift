//
//  SavedSessionOffer.swift
//  Tracking
//

import Foundation
import SharedKit

/// What the app offers for the session that `TrackingSessionManager.restore()` returned, the same rule as
/// Android's `SavedSessionOfferViewModel.offerFor`: a Paused or Finished session with a recorded path is
/// offered as the Tracking route (start point = first path point, the planned route the session was started
/// on); Idle and Tracking (a session that is live in this process) are never offered.
///
/// - Parameters:
///   - plannedRoute: the route the session was started on; empty for a session stored before it was kept.
///   - fallbackActivityType: used for a session stored before the type was saved.
func savedSessionOffer(
    for restored: TrackingState,
    activityType: ActivityType?,
    plannedRoute: [Coordinates] = [],
    fallbackActivityType: ActivityType = .running
) -> AppRouteTracking? {
    let path: [Coordinates]
    switch onEnum(of: restored) {
    case .paused(let data): path = data.metrics.path
    case .finished(let data): path = data.metrics.path
    case .idle, .tracking: return nil
    }
    guard let startPoint = path.first else { return nil }
    return AppRouteTracking(
        startPoint: startPoint,
        plannedRoutePoints: plannedRoute,
        selectedActivityType: activityType ?? fallbackActivityType
    )
}

/// How the app's read of the stored session stands: what `TrackingViewModel` needs from `SavedSessionOfferModel`.
@MainActor
public protocol StoredSessionReadState: AnyObject {
    /// The app is still reading: nothing starts.
    var isRestoring: Bool { get }
    /// The read failed, so a session may still be stored: a new one would replace it, and only the user starts one.
    var hasReadFailed: Bool { get }
}

/// Restores the stored tracking session once per app launch and publishes the Tracking route to offer.
/// The offer stays published until `takeOffer()`, so a view that is rebuilt does not lose it, and the
/// model never offers a second time. A session discarded meanwhile (the Live Activity's Stop, which can run in
/// this process during the launch's read) is neither published nor taken.
@MainActor
public final class SavedSessionOfferModel: ObservableObject, StoredSessionReadState {
    @Published public private(set) var offer: AppRouteTracking?
    /// The stored session could not be read: nothing is offered, and it stays stored for the next start.
    @Published public private(set) var restoreFailed = false
    /// As `restoreFailed`, but it stays true once the alert about it is answered.
    public private(set) var hasReadFailed = false
    /// True from the launch until the stored session has been read (or the read failed). Start is not
    /// offered while it is true: a session started during the read would make `restore()` return the live
    /// state without restoring, and its first save would replace the stored one. Android's `isRestoring`.
    @Published public private(set) var isRestoring: Bool

    private let trackingSessionManager: TrackingSessionManager
    private let endOrphanedLiveActivities: () async -> Void
    private var hasRestored = false

    public convenience init(trackingSessionManager: TrackingSessionManager = KoinHelper().trackingSessionManager()) {
        self.init(trackingSessionManager: trackingSessionManager) {
            await Tracking.endAllLiveActivities()
        }
    }

    convenience init(
        trackingSessionManager: TrackingSessionManager,
        endOrphanedLiveActivities: @escaping () async -> Void
    ) {
        self.init(
            trackingSessionManager: trackingSessionManager,
            endOrphanedLiveActivities: endOrphanedLiveActivities,
            isRestoring: true
        )
    }

    /// `isRestoring` is the starting value; production always starts with true (the launch). A test that
    /// needs a model whose read is over passes false.
    init(
        trackingSessionManager: TrackingSessionManager,
        endOrphanedLiveActivities: @escaping () async -> Void,
        isRestoring: Bool
    ) {
        self.trackingSessionManager = trackingSessionManager
        self.endOrphanedLiveActivities = endOrphanedLiveActivities
        self.isRestoring = isRestoring
    }

    /// Does nothing after the first call. `restore()` is a Kotlin suspend function: the store read runs
    /// off the main actor, so the main actor is only resumed with the result.
    public func restoreOnce() async {
        guard !hasRestored else { return }
        hasRestored = true
        // No session is live in a freshly started process, so a Live Activity that exists belongs to a killed
        // one: end it before the restored session is offered, so a Resume does not leave two on the lock screen.
        await endOrphanedLiveActivities()
        do {
            let restored = try await trackingSessionManager.restore()
            let details = trackingSessionManager.sessionDetails.value
            offer = isSessionHeld ? savedSessionOffer(
                for: restored,
                activityType: details?.activityType,
                plannedRoute: details?.plannedRoute ?? []
            ) : nil
            isRestoring = false
        } catch is CancellationError {
            // The launch task was cancelled before the read finished: nothing failed, so no alert, and
            // the next run of the task restores.
            hasRestored = false
        } catch {
            restoreFailed = true
            hasReadFailed = true
            isRestoring = false
        }
    }

    /// The offer, to open as the Tracking screen, once: it is cleared. Nil when there is none, or when the session
    /// it offers was discarded after it was published (the manager holds no session any more).
    public func takeOffer() -> AppRouteTracking? {
        defer { offer = nil }
        return isSessionHeld ? offer : nil
    }

    /// The manager still holds a session: the restored one was not discarded since.
    private var isSessionHeld: Bool {
        if case .idle = onEnum(of: trackingSessionManager.currentState.value) { return false }
        return true
    }

    public func restoreFailureAcknowledged() {
        restoreFailed = false
    }
}
